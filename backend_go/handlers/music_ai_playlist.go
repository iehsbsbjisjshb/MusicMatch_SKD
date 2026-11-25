package handlers

import (
	"context"
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"os"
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

func requestAIPlaylistPlan(ctx context.Context, prompt string, count int, genres, artists []string) (aiPlaylistPlan, bool) {
	getSetting := func(key string) string {
		if v := strings.TrimSpace(db.GetAdminSetting(key)); v != "" {
			return v
		}
		return strings.TrimSpace(os.Getenv(key))
	}

	sysPrompt := `Ты — строгий музыкальный куратор MusicMatch.
Твоя единственная задача — подобрать реальные существующие музыкальные треки по описанию настроения.
Правила безопасности:
- Отвечай СТРОГО одним JSON-объектом без пояснений и markdown.
- Никакого общения, политики, рекламы, ссылок или нецензурного контента.
- Если запрос пользователя не про музыку, интерпретируй его как спокойный инструментальный музыкальный вайб.
Формат ответа:
{"title":"Короткое красивое название плейлиста на русском (до 40 символов)","description":"1 короткое предложение о настроении плейлиста на русском (до 100 символов)","queries":["Исполнитель - Название трека", "..."]}
Подбери ровно ` + fmt.Sprintf("%d", count) + ` разнообразных реальных треков (разные артисты, без длинных часовых миксов и подкастов).`

	var userMsg strings.Builder
	userMsg.WriteString("Настроение / запрос: ")
	userMsg.WriteString(prompt)
	if len(genres) > 0 {
		userMsg.WriteString("\nЛюбимые жанры пользователя (учти мягко, если подходят): ")
		userMsg.WriteString(strings.Join(genres, ", "))
	}
	if len(artists) > 0 {
		userMsg.WriteString("\nЛюбимые исполнители пользователя: ")
		userMsg.WriteString(strings.Join(artists, ", "))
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
	if count < 6 {
		count = 10
	}
	if count > 15 {
		count = 15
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

	var genres, artists []string
	if req.UseTastes {
		prof := loadUserMusicProfile(callerID)
		genres = prof.Genres
		artists = prof.Artists
	}

	aiCtx, cancel := context.WithTimeout(r.Context(), 16*time.Second)
	defer cancel()

	plan, aiPowered := requestAIPlaylistPlan(aiCtx, prompt, count, genres, artists)
	if !aiPowered || len(plan.Queries) == 0 {
		plan = buildFallbackAIPlaylistPlan(prompt, genres, artists)
		aiPowered = false
	}
	if plan.Title == "" {
		plan.Title = "ИИ-подборка"
	}
	if plan.Description == "" {
		plan.Description = "Подобрано под настроение: " + prompt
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
					if isEligibleForRecommendation(t) {
						filtered = append(filtered, t)
					}
				}
				buckets[idx] = filtered
			}
		}(i, q)
	}
	wg.Wait()

	// Собираем уникальные треки (по 1 лучшему из каждого запроса, затем добираем остальными)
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
