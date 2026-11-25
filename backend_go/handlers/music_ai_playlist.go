package handlers

import (
	"context"
	"encoding/json"
	"fmt"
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
	// Снимаем возможную markdown-обёртку ```json ... ```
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
	plan.Queries = sanitizeStringSlice(plan.Queries, 14, 90)
	if len(plan.Queries) == 0 {
		return aiPlaylistPlan{}, false
	}
	return plan, true
}

var aiTrackCountRegex = regexp.MustCompile(`(?i)(?:^|\s|из\s+)(\d{1,2})\s*(?:трек(?:а|ов)?|пес(?:ня|ни|ен)|композиц(?:ия|ии|ий)|штук(?:и|а)?|tracks?|songs?)(?:\s|[.,!?]|$)`)

func extractRequestedTrackCount(prompt string) int {
	m := aiTrackCountRegex.FindStringSubmatch(prompt)
	if len(m) < 2 {
		return 0
	}
	n, err := strconv.Atoi(m[1])
	if err != nil || n < 1 {
		return 0
	}
	if n > 20 {
		return 20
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
		strings.Contains(lower, "• ") && strings.Contains(lower, " op")
}

func requestAIPlaylistPlan(ctx context.Context, prompt string, count int, genres []string, directHints []string) (aiPlaylistPlan, bool) {
	getSetting := func(key string) string {
		if v := strings.TrimSpace(db.GetAdminSetting(key)); v != "" {
			return v
		}
		return strings.TrimSpace(os.Getenv(key))
	}

	sysPrompt := `Ты — строгий музыкальный куратор MusicMatch.
Твоя единственная задача — подобрать реальные существующие музыкальные треки СТРОГО по запросу пользователя.
Главные правила:
- Запрос пользователя — АБСОЛЮТНЫЙ ПРИОРИТЕТ. Подбирай треки только в духе, жанре и языке этого запроса.
- Если запрос — название группы, исполнителя, трека или аббревиатура (например «ШГШ», «ДК», «Кино», «Нервы», «Miyagi»), подбери треки этого исполнителя и близких по звучанию артистов той же сцены и языка.
- НИКОГДА не подставляй аниме-опенинги, J-Pop или японский рок, если пользователь явно не просил аниме или японскую музыку.
- Отвечай СТРОГО одним JSON-объектом без пояснений и markdown.
- Никакого общения, политики, рекламы, ссылок или нецензурного контента.
Формат ответа:
{"title":"Короткое точное название плейлиста на русском (до 40 символов)","description":"1 короткое предложение о звучании плейлиста на русском (до 100 символов)","queries":["Исполнитель - Название трека", "..."]}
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

	for _, key := range splitAPIKeys(getSetting("GROQ_API_KEY")) {
		ans, err := requestOpenAICompatibleReply(ctx, "https://api.groq.com/openai/v1/chat/completions", key, "llama-3.3-70b-versatile", sysPrompt, userMsg.String(), nil)
		if plan, ok := tryReply(ans, err, "Groq"); ok {
			return plan, true
		}
	}
	for _, key := range splitAPIKeys(getSetting("GEMINI_API_KEY")) {
		ans, err := requestDirectGeminiReply(ctx, key, sysPrompt, userMsg.String(), nil)
		if plan, ok := tryReply(ans, err, "Gemini"); ok {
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

func buildFallbackAIPlaylistPlan(prompt string, genres, artists []string) aiPlaylistPlan {
	cleanPrompt := strings.TrimSpace(prompt)
	title := cleanPrompt
	if runes := []rune(title); len(runes) > 36 {
		title = strings.TrimSpace(string(runes[:36])) + "…"
	}
	if title == "" {
		title = "Персональный микс"
	}

	queries := make([]string, 0, 6)
	seen := make(map[string]struct{})
	addQ := func(q string) {
		q = strings.TrimSpace(q)
		if q == "" {
			return
		}
		k := strings.ToLower(q)
		if _, dup := seen[k]; dup {
			return
		}
		seen[k] = struct{}{}
		queries = append(queries, q)
	}

	addQ(cleanPrompt)
	addQ(cleanPrompt + " музыка")
	for i, a := range artists {
		if i >= 2 {
			break
		}
		addQ(a)
	}
	for i, g := range genres {
		if i >= 2 {
			break
		}
		if clean := stripLeadingDecorations(g); clean != "" {
			addQ(clean + " " + cleanPrompt)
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
	if count > 20 {
		count = 20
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

	// 1. Сначала делаем прямой поиск по самому запросу (например, если ввели группу «ШГШ» или артиста)
	var directTracks []models.Track
	var directHints []string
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

	aiCtx, cancel := context.WithTimeout(r.Context(), 16*time.Second)
	defer cancel()

	plan, aiPowered := requestAIPlaylistPlan(aiCtx, prompt, count, genres, directHints)
	if !aiPowered || len(plan.Queries) == 0 {
		plan = buildFallbackAIPlaylistPlan(prompt, genres, nil)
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
	if len(queries) > 12 {
		queries = queries[:12]
	}
	buckets := make([][]models.Track, len(queries))
	var wg sync.WaitGroup
	sem := make(chan struct{}, 5)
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

	// Собираем уникальные треки: сначала до 3 лучших прямых совпадений по запросу, затем подбор ИИ
	seenIDs := make(map[string]struct{})
	seenKeys := make(map[string]struct{})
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
			seenKeys[titleKey] = struct{}{}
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
