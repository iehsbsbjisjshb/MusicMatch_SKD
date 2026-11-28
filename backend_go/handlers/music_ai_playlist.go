package handlers

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"log"
	"net/http"
	"os"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"

	"musicmatch-backend/db"
	"musicmatch-backend/models"
)

const (
	aiPlaylistDailyLimit = 10
	aiPlaylistMaxPrompt  = 160
	aiPlaylistMaxTracks  = 30
)

type aiPlaylistQuota struct {
	day   string
	count int
}

var (
	aiPlaylistQuotaMu sync.Mutex
	aiPlaylistQuotas  = make(map[string]*aiPlaylistQuota)

	// Хук для подмены поиска в unit-тестах
	aiPlaylistSearchFn = searchMusicWithSource
)

func consumeAIPlaylistQuota(userID string, now time.Time) (allowed bool, remaining int) {
	if userID == "" {
		return false, 0
	}
	day := now.UTC().Format("2006-01-02")
	aiPlaylistQuotaMu.Lock()
	defer aiPlaylistQuotaMu.Unlock()

	if len(aiPlaylistQuotas) > 5000 {
		for k, v := range aiPlaylistQuotas {
			if v.day != day {
				delete(aiPlaylistQuotas, k)
			}
		}
	}

	q, ok := aiPlaylistQuotas[userID]
	if !ok || q.day != day {
		q = &aiPlaylistQuota{day: day, count: 0}
		aiPlaylistQuotas[userID] = q
	}
	if q.count >= aiPlaylistDailyLimit {
		return false, 0
	}
	q.count++
	return true, aiPlaylistDailyLimit - q.count
}

func peekAIPlaylistRemaining(userID string, now time.Time) int {
	if userID == "" {
		return 0
	}
	day := now.UTC().Format("2006-01-02")
	aiPlaylistQuotaMu.Lock()
	defer aiPlaylistQuotaMu.Unlock()
	q, ok := aiPlaylistQuotas[userID]
	if !ok || q.day != day {
		return aiPlaylistDailyLimit
	}
	rem := aiPlaylistDailyLimit - q.count
	if rem < 0 {
		return 0
	}
	return rem
}

type aiPlaylistPlan struct {
	Title       string   `json:"title"`
	Description string   `json:"description"`
	Queries     []string `json:"queries"`
}

func parseAIPlaylistPlan(raw string) (aiPlaylistPlan, bool) {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return aiPlaylistPlan{}, false
	}
	if start := strings.Index(trimmed, "{"); start >= 0 {
		if end := strings.LastIndex(trimmed, "}"); end > start {
			trimmed = trimmed[start : end+1]
		}
	}
	var plan aiPlaylistPlan
	if err := json.Unmarshal([]byte(trimmed), &plan); err != nil {
		return aiPlaylistPlan{}, false
	}
	plan.Title = sanitizeServerPayload(plan.Title)
	if runes := []rune(plan.Title); len(runes) > 48 {
		plan.Title = strings.TrimSpace(string(runes[:48]))
	}
	plan.Description = sanitizeServerPayload(plan.Description)
	if runes := []rune(plan.Description); len(runes) > 120 {
		plan.Description = strings.TrimSpace(string(runes[:120]))
	}
	plan.Queries = sanitizeStringSlice(plan.Queries, aiPlaylistMaxTracks, 90)
	if len(plan.Queries) == 0 {
		return aiPlaylistPlan{}, false
	}
	return plan, true
}

var aiTrackCountRegex = regexp.MustCompile(`(?i)(?:^|\s|из\s+)(\d{1,3})\s*(?:[\p{L}-]+\s+){0,2}(?:трек(?:а|ов)?|пес(?:ня|ни|ен|ню|ек)?|композиц(?:ия|ии|ий)|штук(?:и|а)?|tracks?|songs?)(?:\s|[.,!?]|$)`)

var (
	aiDedupParensRegex = regexp.MustCompile(`\s*[\(\[\{][^)\]\}]*[\)\]\}]`)
	aiDedupSpacesRegex = regexp.MustCompile(`\s+`)
)

// normalizeTrackTitleForDedup приводит название трека к базовой форме, чтобы отсеивать
// дубликаты вроде "Get Lucky (Radio Edit)" и "Get Lucky [Original Version] - Daft Punk".
func normalizeTrackTitleForDedup(title, artist string) string {
	t := strings.ToLower(strings.TrimSpace(title))
	if t == "" {
		return ""
	}
	t = aiDedupParensRegex.ReplaceAllString(t, " ")
	if a := strings.ToLower(strings.TrimSpace(artist)); a != "" {
		if idx := strings.Index(t, " - "+a); idx > 0 {
			t = t[:idx]
		}
		if strings.HasPrefix(t, a+" - ") {
			t = strings.TrimPrefix(t, a+" - ")
		}
	}
	t = strings.Trim(t, " -–—|•.,!?\"'")
	t = aiDedupSpacesRegex.ReplaceAllString(t, " ")
	return strings.TrimSpace(t)
}

func extractRequestedTrackCount(prompt string) int {
	m := aiTrackCountRegex.FindStringSubmatch(prompt)
	if len(m) < 2 {
		return 0
	}
	n, err := strconv.Atoi(m[1])
	if err != nil || n < 1 {
		return 0
	}
	if n > aiPlaylistMaxTracks {
		return aiPlaylistMaxTracks
	}
	return n
}

func promptRequestsAnime(prompt string) bool {
	lower := strings.ToLower(prompt)
	for _, kw := range []string{"аниме", "anime", "опенинг", "opening", "j-pop", "jpop", "j-rock", "jrock", "японск", "japanese", "ost", "наруто", "naruto", "клинок", "блич"} {
		if strings.Contains(lower, kw) {
			return true
		}
	}
	return false
}

func isUnwantedAnimeTrack(t models.Track) bool {
	if strings.EqualFold(strings.TrimSpace(t.Source), "anime") {
		return true
	}
	lower := strings.ToLower(t.Title)
	return strings.Contains(lower, " op 1") ||
		strings.Contains(lower, " op 2") ||
		strings.Contains(lower, " op 3") ||
		strings.Contains(lower, " op 4") ||
		strings.Contains(lower, " ed 1") ||
		strings.Contains(lower, " ed 2") ||
		(strings.Contains(lower, "• ") && strings.Contains(lower, " op"))
}

// shouldRunDirectEntitySearch определяет, похож ли запрос на короткое имя группы/артиста
// (например «ШГШ», «Кино», «Daft Punk»), а не на длинную команду вроде «Дай плейлист из эмбиента 50 треков».
func shouldRunDirectEntitySearch(prompt string) bool {
	words := strings.Fields(strings.ToLower(prompt))
	if len(words) == 0 || len(words) > 3 {
		return false
	}
	commandWords := []string{
		"дай", "собери", "сделай", "создай", "подбери", "плейлист", "плелийст",
		"сборник", "музык", "музик", "трек", "песен", "песн", "настроени",
	}
	for _, w := range words {
		for _, cmd := range commandWords {
			if strings.Contains(w, cmd) {
				return false
			}
		}
	}
	return true
}

// requestGeminiPlaylistJSON запрашивает у Gemini строгий JSON с responseMimeType=application/json
// и достаточным maxOutputTokens (2048), чтобы списки до 30 треков никогда не обрезались.
func requestGeminiPlaylistJSON(ctx context.Context, apiKey, sysPrompt, userText string) (string, error) {
	modelsToTry := []string{
		"gemini-2.5-flash",
		"gemini-2.5-flash-lite",
		"gemini-2.0-flash",
		"gemini-flash-lite-latest",
		"gemini-3.1-flash-lite-preview",
	}
	var lastErr error
	for _, modelName := range modelsToTry {
		for attempt := 0; attempt < 2; attempt++ {
			payload := map[string]interface{}{
				"systemInstruction": map[string]interface{}{
					"parts": []map[string]string{{"text": sysPrompt}},
				},
				"contents": []map[string]interface{}{
					{
						"role":  "user",
						"parts": []map[string]string{{"text": userText}},
					},
				},
				"generationConfig": map[string]interface{}{
					"temperature":      0.7,
					"maxOutputTokens":  2048,
					"responseMimeType": "application/json",
				},
			}
			rawJSON, _ := json.Marshal(payload)
			mCtx, cancel := context.WithTimeout(ctx, 12*time.Second)
			endpoint := fmt.Sprintf("https://generativelanguage.googleapis.com/v1beta/models/%s:generateContent?key=%s", modelName, apiKey)
			req, err := http.NewRequestWithContext(mCtx, http.MethodPost, endpoint, bytes.NewReader(rawJSON))
			if err != nil {
				cancel()
				lastErr = err
				break
			}
			req.Header.Set("Content-Type", "application/json; charset=utf-8")
			resp, err := aiProxyClient.Do(req)
			if err != nil {
				cancel()
				lastErr = err
				break
			}
			bodyBytes, _ := io.ReadAll(io.LimitReader(resp.Body, 512*1024))
			resp.Body.Close()
			cancel()

			if resp.StatusCode == http.StatusServiceUnavailable || resp.StatusCode == http.StatusTooManyRequests {
				lastErr = fmt.Errorf("gemini %s status %d", modelName, resp.StatusCode)
				if attempt == 0 {
					time.Sleep(500 * time.Millisecond)
					continue
				}
				break
			}
			if resp.StatusCode != http.StatusOK {
				lastErr = fmt.Errorf("gemini %s status %d", modelName, resp.StatusCode)
				break
			}
			var parsed struct {
				Candidates []struct {
					Content struct {
						Parts []struct {
							Text string `json:"text"`
						} `json:"parts"`
					} `json:"content"`
				} `json:"candidates"`
			}
			if err := json.Unmarshal(bodyBytes, &parsed); err == nil && len(parsed.Candidates) > 0 {
				var sb strings.Builder
				for _, p := range parsed.Candidates[0].Content.Parts {
					sb.WriteString(p.Text)
				}
				ans := strings.TrimSpace(sb.String())
				if ans != "" {
					return ans, nil
				}
			}
			break
		}
	}
	if lastErr == nil {
		lastErr = fmt.Errorf("gemini empty response")
	}
	return "", lastErr
}

func requestAIPlaylistPlan(ctx context.Context, prompt string, count int, genres []string, directHints []string) (aiPlaylistPlan, bool) {
	getSetting := func(key string) string {
		if v := strings.TrimSpace(db.GetAdminSetting(key)); v != "" {
			return v
		}
		return strings.TrimSpace(os.Getenv(key))
	}

	sysPrompt := `Ты — профессиональный музыкальный куратор MusicMatch.
Твоя единственная задача — подобрать реальные существующие музыкальные треки СТРОГО по запросу пользователя.
Главные правила:
- Запрос пользователя — АБСОЛЮТНЫЙ ПРИОРИТЕТ. Подбирай треки только в нужном жанре, настроении и языке.
- Понимай опечатки и разговорный русский (например «амбишент» = ambient/эмбиент, «плелийст» = плейлист, «музики» = музыки, «фонг» = фонк). Игнорируй служебные слова («дай», «собери», «сборник», «плейлист»).
- Если запрос — название группы, исполнителя или аббревиатура (например «ШГШ», «ДК», «Кино», «Нервы», «Miyagi»), подбери треки этого исполнителя и близких по звучанию артистов той же сцены и языка.
- НИКОГДА не подставляй аниме-опенинги, J-Pop или случайный русский рэп (MACAN и т.п.), если пользователь просил другой жанр (например эмбиент, рок, джаз, классику).
- Отвечай СТРОГО одним JSON-объектом без пояснений и markdown.
Формат ответа:
{"title":"Короткое красивое название плейлиста на русском (до 40 символов)","description":"1 короткое предложение о звучании плейлиста на русском (до 100 символов)","queries":["Исполнитель - Название трека", "..."]}
Подбери ровно ` + fmt.Sprintf("%d", count) + ` разнообразных реальных треков (без часовых миксов, подкастов и 30-секундных превью).`

	var userMsg strings.Builder
	userMsg.WriteString("ОСНОВНОЙ ЗАПРОС ПОЛЬЗОВАТЕЛЯ: ")
	userMsg.WriteString(prompt)
	if len(directHints) > 0 {
		userMsg.WriteString("\nРеальные треки, найденные по этому запросу (ориентируйся на их стиль и сцену): ")
		userMsg.WriteString(strings.Join(directHints, "; "))
	}
	if len(genres) > 0 {
		limit := len(genres)
		if limit > 4 {
			limit = 4
		}
		cleanGenres := make([]string, 0, limit)
		for _, g := range genres[:limit] {
			if c := stripLeadingDecorations(g); c != "" {
				cleanGenres = append(cleanGenres, c)
			}
		}
		if len(cleanGenres) > 0 {
			userMsg.WriteString("\nДополнительный контекст жанров (учитывай ТОЛЬКО если не противоречит основному запросу): ")
			userMsg.WriteString(strings.Join(cleanGenres, ", "))
		}
	}

	tryReply := func(ans string, err error, provider string) (aiPlaylistPlan, bool) {
		if err != nil {
			log.Printf("[AI Playlist] %s err: %v", provider, err)
			return aiPlaylistPlan{}, false
		}
		if plan, ok := parseAIPlaylistPlan(ans); ok {
			return plan, true
		}
		log.Printf("[AI Playlist] %s returned unparseable JSON", provider)
		return aiPlaylistPlan{}, false
	}

	for _, key := range splitAPIKeys(getSetting("GEMINI_API_KEY")) {
		ans, err := requestGeminiPlaylistJSON(ctx, key, sysPrompt, userMsg.String())
		if plan, ok := tryReply(ans, err, "Gemini"); ok {
			return plan, true
		}
	}
	for _, key := range splitAPIKeys(getSetting("GROQ_API_KEY")) {
		ans, err := requestOpenAICompatibleReply(ctx, "https://api.groq.com/openai/v1/chat/completions", key, "llama-3.3-70b-versatile", sysPrompt, userMsg.String(), nil)
		if plan, ok := tryReply(ans, err, "Groq"); ok {
			return plan, true
		}
	}
	for _, key := range splitAPIKeys(getSetting("OPENROUTER_API_KEY")) {
		ans, err := requestOpenAICompatibleReply(ctx, "https://openrouter.ai/api/v1/chat/completions", key, "meta-llama/llama-3.3-70b-instruct:free", sysPrompt, userMsg.String(), nil)
		if plan, ok := tryReply(ans, err, "OpenRouter"); ok {
			return plan, true
		}
	}
	return aiPlaylistPlan{}, false
}

var fallbackNoiseWords = map[string]struct{}{
	"дай": {}, "мне": {}, "собери": {}, "сделай": {}, "создай": {}, "подбери": {},
	"пожалуйста": {}, "плейлист": {}, "плелийст": {}, "плейлиста": {}, "сборник": {},
	"музыки": {}, "музики": {}, "музыка": {}, "музыку": {}, "из": {}, "для": {},
	"треков": {}, "трека": {}, "трек": {}, "песен": {}, "песни": {}, "песня": {},
	"штук": {}, "штуки": {}, "playlist": {}, "tracks": {}, "songs": {}, "music": {},
}

func stripFallbackNoiseWords(prompt string) string {
	tokens := strings.Fields(prompt)
	kept := make([]string, 0, len(tokens))
	for _, tok := range tokens {
		clean := strings.Trim(tok, ".,!?;:\"'()[]")
		if clean == "" {
			continue
		}
		if _, err := strconv.Atoi(clean); err == nil {
			continue
		}
		if _, isNoise := fallbackNoiseWords[strings.ToLower(clean)]; isNoise {
			continue
		}
		kept = append(kept, clean)
	}
	return strings.Join(kept, " ")
}

func buildFallbackAIPlaylistPlan(prompt string, genres []string) aiPlaylistPlan {
	lower := strings.ToLower(prompt)

	// Умные курированные fallback-наборы для популярных жанров (включая опечатки)
	switch {
	case strings.Contains(lower, "амби") ||
		strings.Contains(lower, "эмби") ||
		strings.Contains(lower, "абишент") ||
		strings.Contains(lower, "абиент") ||
		strings.Contains(lower, "ambient"):
		return aiPlaylistPlan{
			Title:       "Атмосферный Ambient",
			Description: "Глубокий и спокойный эмбиент для погружения и отдыха",
			Queries: []string{
				"Brian Eno - An Ending (Ascent)",
				"Aphex Twin - #3 (Rhubarb)",
				"Boards of Canada - Dayvan Cowboy",
				"Tycho - Awake",
				"Carbon Based Lifeforms - Photosynthesis",
				"Hammock - Breathturn",
				"Stars of the Lid - Requiem for Dying Mothers",
				"Ólafur Arnalds - Near Light",
				"Nils Frahm - Says",
				"Grouper - Headache",
				"Loscil - Endless Falls",
				"Max Richter - On the Nature of Daylight",
				"Hiroshi Yoshimura - Green",
				"William Basinski - Disintegration Loops",
				"Tim Hecker - Virgins",
				"Biosphere - Kobresia",
			},
		}
	case strings.Contains(lower, "фонк") || strings.Contains(lower, "phonk"):
		return aiPlaylistPlan{
			Title:       "Ночной Phonk",
			Description: "Плотный дрифт-фонк и агрессивный бас",
			Queries: []string{
				"KORDHELL - MURDER IN MY MIND",
				"DVRST - Close Eyes",
				"INTERWORLD - METAMORPHOSIS",
				"PlayaPhonk - PHONKY TOWN",
				"KSLV Noh - Override",
				"LXST CXNTURY - ODIUM",
				"Hensonn - Sahara",
				"Pharmacist - North Memphis",
			},
		}
	case strings.Contains(lower, "lo-fi") || strings.Contains(lower, "lofi") || strings.Contains(lower, "лоуфай") || strings.Contains(lower, "лоу-фай"):
		return aiPlaylistPlan{
			Title:       "Тёплый Lo-Fi",
			Description: "Спокойные lo-fi биты для учёбы и отдыха",
			Queries: []string{
				"Nujabes - Feather",
				"Jinsang - Affection",
				"Idealism - Controlla",
				"eevee - Viola",
				"Kupla - Kingdom in Blue",
				"SwuM - Rick & Morty",
				"L'Indécis - Soulful",
				"potsu - Just Friends",
			},
		}
	}

	cleaned := stripFallbackNoiseWords(prompt)
	if cleaned == "" {
		cleaned = strings.TrimSpace(prompt)
	}
	title := cleaned
	if runes := []rune(title); len(runes) > 36 {
		title = strings.TrimSpace(string(runes[:36])) + "…"
	}
	if title == "" {
		title = "Персональный микс"
	}

	queries := []string{cleaned}
	if !strings.Contains(strings.ToLower(cleaned), "music") {
		queries = append(queries, cleaned+" music")
	}
	for i, g := range genres {
		if i >= 2 {
			break
		}
		if c := stripLeadingDecorations(g); c != "" {
			queries = append(queries, c+" "+cleaned)
		}
	}

	return aiPlaylistPlan{
		Title:       title,
		Description: "Подборка треков по запросу «" + title + "»",
		Queries:     queries,
	}
}

// POST /music/ai-playlist — безопасный ИИ-подбор плейлиста по настроению (JSON-only + дневной лимит)
// GET /music/ai-playlist — возвращает остаток дневного лимита генераций
func MusicAIPlaylistHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	callerID := extractBearerUserID(r)
	if callerID == "" {
		sendJSONError(w, "Требуется авторизация", http.StatusUnauthorized)
		return
	}

	if r.Method == http.MethodGet {
		json.NewEncoder(w).Encode(map[string]interface{}{
			"remaining_today": peekAIPlaylistRemaining(callerID, time.Now()),
			"daily_limit":     aiPlaylistDailyLimit,
		})
		return
	}

	if r.Method != http.MethodPost {
		sendJSONError(w, "Метод не поддерживается", http.StatusMethodNotAllowed)
		return
	}

	var req struct {
		Prompt    string `json:"prompt"`
		Count     int    `json:"count"`
		UseTastes bool   `json:"use_tastes"`
	}
	if err := decodeJSONLimited(w, r, &req, 8*1024); err != nil {
		sendJSONError(w, "Неверный JSON", http.StatusBadRequest)
		return
	}

	prompt := sanitizeServerPayload(req.Prompt)
	if runes := []rune(prompt); len(runes) > aiPlaylistMaxPrompt {
		prompt = strings.TrimSpace(string(runes[:aiPlaylistMaxPrompt]))
	}
	if prompt == "" {
		sendJSONError(w, "Опишите настроение или стиль музыки", http.StatusBadRequest)
		return
	}

	count := req.Count
	if count < 1 {
		count = 10
	}
	if count > aiPlaylistMaxTracks {
		count = aiPlaylistMaxTracks
	}
	if fromPrompt := extractRequestedTrackCount(prompt); fromPrompt > 0 {
		count = fromPrompt
	}

	allowed, remaining := consumeAIPlaylistQuota(callerID, time.Now())
	if !allowed {
		w.WriteHeader(http.StatusTooManyRequests)
		json.NewEncoder(w).Encode(map[string]interface{}{
			"error":           "Дневной лимит ИИ-подборок (10 в сутки) исчерпан. Возвращайтесь завтра!",
			"remaining_today": 0,
			"daily_limit":     aiPlaylistDailyLimit,
		})
		return
	}

	var genres []string
	if req.UseTastes {
		prof := loadUserMusicProfile(callerID)
		genres = prof.Genres
	}

	allowAnime := promptRequestsAnime(prompt)

	// 1. Прямой поиск только для коротких названий артистов/групп (например «ШГШ», «Кино»)
	var directTracks []models.Track
	var directHints []string
	if shouldRunDirectEntitySearch(prompt) {
		if found, err := aiPlaylistSearchFn(prompt, "all", 6); err == nil {
			for _, t := range found {
				if !isEligibleForRecommendation(t) {
					continue
				}
				if !allowAnime && isUnwantedAnimeTrack(t) {
					continue
				}
				directTracks = append(directTracks, t)
				if len(directHints) < 4 {
					hint := strings.TrimSpace(t.Artist) + " - " + strings.TrimSpace(t.Title)
					directHints = append(directHints, hint)
				}
			}
		}
	}

	aiCtx, cancel := context.WithTimeout(r.Context(), 22*time.Second)
	defer cancel()

	plan, aiPowered := requestAIPlaylistPlan(aiCtx, prompt, count, genres, directHints)
	if !aiPowered || len(plan.Queries) == 0 {
		plan = buildFallbackAIPlaylistPlan(prompt, genres)
		aiPowered = false
	}
	if plan.Title == "" {
		plan.Title = "ИИ-подборка"
	}
	if plan.Description == "" {
		plan.Description = "Подобрано по запросу: " + prompt
	}

	// Параллельно ищем реальные треки по каждому запросу из плана
	queries := plan.Queries
	if len(queries) > aiPlaylistMaxTracks {
		queries = queries[:aiPlaylistMaxTracks]
	}
	buckets := make([][]models.Track, len(queries))
	var wg sync.WaitGroup
	sem := make(chan struct{}, 8)
	for i, q := range queries {
		wg.Add(1)
		go func(idx int, query string) {
			defer wg.Done()
			sem <- struct{}{}
			defer func() { <-sem }()
			if tracks, err := aiPlaylistSearchFn(query, "all", 4); err == nil {
				filtered := make([]models.Track, 0, len(tracks))
				for _, t := range tracks {
					if !isEligibleForRecommendation(t) {
						continue
					}
					if !allowAnime && isUnwantedAnimeTrack(t) {
						continue
					}
					filtered = append(filtered, t)
				}
				buckets[idx] = filtered
			}
		}(i, q)
	}
	wg.Wait()

	seenIDs := make(map[string]struct{})
	seenKeys := make(map[string]struct{})
	seenBaseTitles := make(map[string]struct{})
	result := make([]models.Track, 0, count)

	addTrack := func(t models.Track) bool {
		idKey := strings.TrimSpace(t.ID)
		if idKey == "" {
			idKey = strings.TrimSpace(t.VideoID)
		}
		if idKey == "" {
			return false
		}
		if _, dup := seenIDs[idKey]; dup {
			return false
		}
		titleKey := strings.ToLower(strings.TrimSpace(t.Artist) + "|" + strings.TrimSpace(t.Title))
		if titleKey != "|" {
			if _, dup := seenKeys[titleKey]; dup {
				return false
			}
		}
		baseTitle := normalizeTrackTitleForDedup(t.Title, t.Artist)
		if baseTitle != "" {
			if _, dup := seenBaseTitles[baseTitle]; dup {
				return false
			}
		}
		if titleKey != "|" {
			seenKeys[titleKey] = struct{}{}
		}
		if baseTitle != "" {
			seenBaseTitles[baseTitle] = struct{}{}
		}
		seenIDs[idKey] = struct{}{}
		result = append(result, t)
		return true
	}

	for i, t := range directTracks {
		if i >= 3 || len(result) >= count {
			break
		}
		addTrack(t)
	}

	// Если план составил ИИ, каждый запрос в queries — это конкретный трек ("Артист - Название"),
	// поэтому берём максимум 1 лучший уникальный трек на запрос, чтобы не плодить Radio Edit / каверы того же трека.
	if aiPowered {
		for _, b := range buckets {
			if len(result) >= count {
				break
			}
			for _, cand := range b {
				if addTrack(cand) {
					break
				}
			}
		}
	} else {
		for round := 0; round < 4 && len(result) < count; round++ {
			for _, b := range buckets {
				if round >= len(b) {
					continue
				}
				addTrack(b[round])
				if len(result) >= count {
					break
				}
			}
		}
	}

	if len(result) > 0 {
		PrewarmTracks(result, 3)
	}

	json.NewEncoder(w).Encode(map[string]interface{}{
		"title":           plan.Title,
		"description":     plan.Description,
		"tracks":          result,
		"ai_powered":      aiPowered,
		"remaining_today": remaining,
		"daily_limit":     aiPlaylistDailyLimit,
	})
}
