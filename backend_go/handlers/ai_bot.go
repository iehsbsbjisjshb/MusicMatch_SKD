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
	"strings"
	"time"

	"musicmatch-backend/db"
	"musicmatch-backend/models"

	"github.com/google/uuid"
)

const defaultAIProxyURL = "https://ai-proxy.iehsbsbjisjshbb.workers.dev/"

var (
	aiProxyClient = &http.Client{Timeout: 35 * time.Second}
	trackMarkerRe = regexp.MustCompile(`(?i)\[TRACK:\s*([^\]]+)\]`)
	playlistTagRe = regexp.MustCompile(`(?is)\[PLAYLIST:\s*([^\]]+)\]`)
	playTagRe     = regexp.MustCompile(`(?is)\[PLAY:\s*([^\]]+)\]`)
	controlTagRe  = regexp.MustCompile(`(?is)\[CONTROL:\s*([^\]]+)\]`)
	discordTagRe  = regexp.MustCompile(`(?is)\[DISCORD:\s*([^\]]+)\]`)
	telegramTagRe = regexp.MustCompile(`(?is)\[TELEGRAM:\s*([^\]]+)\]`)
	navigateTagRe = regexp.MustCompile(`(?is)\[NAVIGATE:\s*([^\]]+)\]`)
)

type aiHistoryItem struct {
	Role string `json:"role"`
	Text string `json:"text"`
}

type aiProxyRequest struct {
	System      string          `json:"system,omitempty"`
	Prompt      string          `json:"prompt"`
	History     []aiHistoryItem `json:"history,omitempty"`
	Temperature float64         `json:"temperature,omitempty"`
	MaxTokens   int             `json:"maxTokens,omitempty"`
}

type aiProxyResponse struct {
	Answer string `json:"answer"`
	Model  string `json:"model"`
	Error  string `json:"error"`
}

type aiPlaylistSpec struct {
	Name        string
	Description string
	TrackQueries []string
}

type aiParsedDirectives struct {
	CleanText    string
	TrackQueries []string
	Playlist     *aiPlaylistSpec
	PlayQuery    string
	ControlCmd   string
	DiscordQuery string
	TelegramQuery string
	NavigateRoute string
}

func getAIProxyURL() string {
	if u := strings.TrimSpace(os.Getenv("AI_PROXY_URL")); u != "" {
		return u
	}
	return defaultAIProxyURL
}

// extractPlainChatText распаковывает текст из обычного сообщения или ::mm_msg:: конверта
func extractPlainChatText(raw string) string {
	trimmed := strings.TrimSpace(raw)
	const prefix = "::mm_msg::"
	if !strings.HasPrefix(trimmed, prefix) {
		return trimmed
	}
	var env struct {
		Kind    string `json:"kind"`
		Text    string `json:"text"`
		ReplyTo *struct {
			Preview string `json:"preview"`
		} `json:"reply_to"`
		Track *struct {
			Title  string `json:"title"`
			Artist string `json:"artist"`
		} `json:"track"`
		Playlist *struct {
			Name       string `json:"name"`
			TrackCount int    `json:"track_count"`
		} `json:"playlist"`
		Action *struct {
			Label string `json:"label"`
		} `json:"action"`
	}
	if err := json.Unmarshal([]byte(strings.TrimPrefix(trimmed, prefix)), &env); err != nil {
		return trimmed
	}
	if env.Kind == "track" && env.Track != nil {
		label := strings.TrimSpace(env.Track.Artist + " — " + env.Track.Title)
		if env.Text != "" {
			return env.Text + " (трек: " + label + ")"
		}
		return "Трек: " + label
	}
	if env.Kind == "playlist" && env.Playlist != nil {
		return fmt.Sprintf("Создан плейлист «%s» (%d треков)", env.Playlist.Name, env.Playlist.TrackCount)
	}
	if env.Kind == "action" && env.Action != nil {
		return "Действие в приложении: " + env.Action.Label
	}
	text := strings.TrimSpace(env.Text)
	if env.ReplyTo != nil && strings.TrimSpace(env.ReplyTo.Preview) != "" && text != "" {
		return fmt.Sprintf("[В ответ на: %s]\n%s", strings.TrimSpace(env.ReplyTo.Preview), text)
	}
	return text
}

func loadBotChatHistory(userID string, limit int) []aiHistoryItem {
	if db.DB == nil || userID == "" {
		return nil
	}
	if limit <= 0 {
		limit = 8
	}
	rows, err := db.DB.Query(
		`SELECT sender_id, payload FROM messages
		 WHERE (sender_id = ? AND recipient_id = 'bot')
		    OR (sender_id = 'bot' AND recipient_id = ?)
		 ORDER BY timestamp DESC LIMIT ?`,
		userID, userID, limit+1,
	)
	if err != nil {
		return nil
	}
	defer rows.Close()

	var rev []aiHistoryItem
	for rows.Next() {
		var senderID, payload string
		if err := rows.Scan(&senderID, &payload); err != nil {
			continue
		}
		if strings.HasPrefix(strings.TrimSpace(payload), "::mm_msg::") {
			continue
		}
		plain := extractPlainChatText(payload)
		if plain == "" {
			continue
		}
		role := "user"
		if senderID == "bot" {
			role = "model"
		}
		rev = append(rev, aiHistoryItem{Role: role, Text: plain})
	}
	// Пропускаем самое последнее сообщение пользователя (оно передаётся в prompt отдельно)
	if len(rev) > 0 && rev[0].Role == "user" {
		rev = rev[1:]
	}
	out := make([]aiHistoryItem, 0, len(rev))
	for i := len(rev) - 1; i >= 0; i-- {
		out = append(out, rev[i])
	}
	return out
}

func loadUserMusicContext(userID string) string {
	if db.DB == nil || userID == "" {
		return ""
	}
	var parts []string

	if username := db.GetUsernameByID(userID); username != "" {
		parts = append(parts, "Имя пользователя: "+username)
	}

	var genresJSON, artistsJSON string
	if err := db.DB.QueryRow(
		`SELECT COALESCE(genres_json, '[]'), COALESCE(artists_json, '[]') FROM user_profiles WHERE user_id = ?`,
		userID,
	).Scan(&genresJSON, &artistsJSON); err == nil {
		var genres, artists []string
		_ = json.Unmarshal([]byte(genresJSON), &genres)
		_ = json.Unmarshal([]byte(artistsJSON), &artists)
		if len(genres) > 0 {
			if len(genres) > 6 {
				genres = genres[:6]
			}
			parts = append(parts, "Любимые жанры: "+strings.Join(genres, ", "))
		}
		if len(artists) > 0 {
			if len(artists) > 6 {
				artists = artists[:6]
			}
			parts = append(parts, "Любимые артисты: "+strings.Join(artists, ", "))
		}
	}

	// Последние 5 лайкнутых треков
	if rows, err := db.DB.Query(
		`SELECT track_json FROM liked_tracks WHERE user_id = ? ORDER BY created_at DESC LIMIT 5`,
		userID,
	); err == nil {
		var liked []string
		for rows.Next() {
			var raw string
			if rows.Scan(&raw) == nil {
				var t models.Track
				if json.Unmarshal([]byte(raw), &t) == nil && t.Title != "" {
					liked = append(liked, strings.TrimSpace(t.Artist+" — "+t.Title))
				}
			}
		}
		rows.Close()
		if len(liked) > 0 {
			parts = append(parts, "Недавние лайки: "+strings.Join(liked, "; "))
		}
	}

	// Плейлисты пользователя
	if rows, err := db.DB.Query(
		`SELECT name FROM playlists WHERE user_id = ? ORDER BY updated_at DESC LIMIT 6`,
		userID,
	); err == nil {
		var pNames []string
		for rows.Next() {
			var name string
			if rows.Scan(&name) == nil && name != "" {
				pNames = append(pNames, name)
			}
		}
		rows.Close()
		if len(pNames) > 0 {
			parts = append(parts, "Плейлисты пользователя: "+strings.Join(pNames, ", "))
		}
	}

	_, _, tgLinked := db.GetTelegramLink(userID)
	_, _, _, _, _, dcLinked := db.GetDiscordLink(userID)
	parts = append(parts, fmt.Sprintf("Интеграции: Telegram=%v, Discord=%v", tgLinked, dcLinked))

	return strings.Join(parts, "\n")
}

func parseAIDirectives(raw string) aiParsedDirectives {
	out := aiParsedDirectives{}

	// [TRACK: ...]
	seen := make(map[string]struct{})
	for _, m := range trackMarkerRe.FindAllStringSubmatch(raw, -1) {
		if len(m) < 2 {
			continue
		}
		q := strings.TrimSpace(m[1])
		if q == "" {
			continue
		}
		key := strings.ToLower(q)
		if _, ok := seen[key]; ok {
			continue
		}
		seen[key] = struct{}{}
		out.TrackQueries = append(out.TrackQueries, q)
		if len(out.TrackQueries) >= 3 {
			break
		}
	}

	// [PLAYLIST: Название | Описание | Трек1 ; Трек2 ; ...]
	if m := playlistTagRe.FindStringSubmatch(raw); len(m) >= 2 {
		parts := strings.SplitN(m[1], "|", 3)
		spec := &aiPlaylistSpec{}
		if len(parts) >= 1 {
			spec.Name = sanitizeServerPayload(parts[0])
		}
		if len(parts) == 2 {
			spec.Description = "Подобрано MusicMatch Bot"
			rawTracks := parts[1]
			for _, q := range strings.Split(rawTracks, ";") {
				cleanQ := strings.TrimSpace(q)
				if cleanQ != "" {
					spec.TrackQueries = append(spec.TrackQueries, cleanQ)
				}
				if len(spec.TrackQueries) >= 6 {
					break
				}
			}
		} else if len(parts) >= 3 {
			spec.Description = sanitizeServerPayload(parts[1])
			for _, q := range strings.Split(parts[2], ";") {
				cleanQ := strings.TrimSpace(q)
				if cleanQ != "" {
					spec.TrackQueries = append(spec.TrackQueries, cleanQ)
				}
				if len(spec.TrackQueries) >= 6 {
					break
				}
			}
		}
		if spec.Name != "" && len(spec.TrackQueries) > 0 {
			if len(spec.Name) > 80 {
				spec.Name = spec.Name[:80]
			}
			if len(spec.Description) > 220 {
				spec.Description = spec.Description[:220]
			}
			out.Playlist = spec
		}
	}

	if m := playTagRe.FindStringSubmatch(raw); len(m) >= 2 {
		out.PlayQuery = strings.TrimSpace(m[1])
	}
	if m := controlTagRe.FindStringSubmatch(raw); len(m) >= 2 {
		cmd := strings.ToLower(strings.TrimSpace(m[1]))
		switch cmd {
		case "pause", "resume", "next", "prev", "shuffle":
			out.ControlCmd = cmd
		}
	}
	if m := discordTagRe.FindStringSubmatch(raw); len(m) >= 2 {
		out.DiscordQuery = strings.TrimSpace(m[1])
	}
	if m := telegramTagRe.FindStringSubmatch(raw); len(m) >= 2 {
		out.TelegramQuery = strings.TrimSpace(m[1])
	}
	if m := navigateTagRe.FindStringSubmatch(raw); len(m) >= 2 {
		route := strings.TrimSpace(m[1])
		switch route {
		case "/discover", "/playlists", "/search", "/home", "/profile":
			out.NavigateRoute = route
		}
	}

	clean := raw
	for _, re := range []*regexp.Regexp{
		trackMarkerRe, playlistTagRe, playTagRe, controlTagRe, discordTagRe, telegramTagRe, navigateTagRe,
	} {
		clean = re.ReplaceAllString(clean, "")
	}
	out.CleanText = strings.TrimSpace(clean)
	return out
}

func splitAPIKeys(raw string) []string {
	var out []string
	for _, part := range strings.Split(raw, ",") {
		k := strings.TrimSpace(part)
		if k != "" {
			out = append(out, k)
		}
	}
	return out
}

func requestDirectGeminiReply(ctx context.Context, apiKey, sysPrompt, userText string, history []aiHistoryItem) (string, error) {
	type geminiPart struct {
		Text string `json:"text"`
	}
	type geminiContent struct {
		Role  string       `json:"role,omitempty"`
		Parts []geminiPart `json:"parts"`
	}

	var contents []geminiContent
	for _, h := range history {
		txt := strings.TrimSpace(h.Text)
		if txt == "" {
			continue
		}
		role := "user"
		if h.Role == "model" || h.Role == "assistant" || h.Role == "bot" {
			role = "model"
		}
		contents = append(contents, geminiContent{
			Role:  role,
			Parts: []geminiPart{{Text: txt}},
		})
	}
	contents = append(contents, geminiContent{
		Role:  "user",
		Parts: []geminiPart{{Text: userText}},
	})

	modelsToTry := []string{
		"gemini-3.1-flash-lite-preview",
		"gemini-flash-lite-latest",
		"gemini-3-flash-preview",
		"gemini-3.1-flash-lite",
	}

	var lastErr error
	for _, modelName := range modelsToTry {
		payload := map[string]interface{}{
			"systemInstruction": map[string]interface{}{
				"parts": []map[string]string{{"text": sysPrompt}},
			},
			"contents": contents,
			"generationConfig": map[string]interface{}{
				"temperature":     0.75,
				"maxOutputTokens": 900,
			},
		}
		rawJSON, _ := json.Marshal(payload)
		mCtx, cancel := context.WithTimeout(ctx, 8*time.Second)
		endpoint := fmt.Sprintf("https://generativelanguage.googleapis.com/v1beta/models/%s:generateContent?key=%s", modelName, apiKey)
		req, err := http.NewRequestWithContext(mCtx, http.MethodPost, endpoint, bytes.NewReader(rawJSON))
		if err != nil {
			cancel()
			lastErr = err
			continue
		}
		req.Header.Set("Content-Type", "application/json; charset=utf-8")
		resp, err := aiProxyClient.Do(req)
		if err != nil {
			cancel()
			lastErr = err
			continue
		}
		bodyBytes, _ := io.ReadAll(io.LimitReader(resp.Body, 256*1024))
		resp.Body.Close()
		cancel()

		if resp.StatusCode != http.StatusOK {
			lastErr = fmt.Errorf("gemini %s status %d: %s", modelName, resp.StatusCode, string(bodyBytes))
			continue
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
	}
	if lastErr == nil {
		lastErr = fmt.Errorf("gemini returned empty response")
	}
	return "", lastErr
}

func requestOpenAICompatibleReply(ctx context.Context, endpoint, apiKey, modelName, sysPrompt, userText string, history []aiHistoryItem) (string, error) {
	type msg struct {
		Role    string `json:"role"`
		Content string `json:"content"`
	}
	msgs := []msg{{Role: "system", Content: sysPrompt}}
	for _, h := range history {
		txt := strings.TrimSpace(h.Text)
		if txt == "" {
			continue
		}
		role := "user"
		if h.Role == "model" || h.Role == "assistant" || h.Role == "bot" {
			role = "assistant"
		}
		msgs = append(msgs, msg{Role: role, Content: txt})
	}
	msgs = append(msgs, msg{Role: "user", Content: userText})

	payload := map[string]interface{}{
		"model":       modelName,
		"messages":    msgs,
		"temperature": 0.75,
		"max_tokens":  900,
	}
	rawJSON, _ := json.Marshal(payload)
	mCtx, cancel := context.WithTimeout(ctx, 15*time.Second)
	defer cancel()

	req, err := http.NewRequestWithContext(mCtx, http.MethodPost, endpoint, bytes.NewReader(rawJSON))
	if err != nil {
		return "", err
	}
	req.Header.Set("Content-Type", "application/json; charset=utf-8")
	req.Header.Set("Authorization", "Bearer "+apiKey)

	resp, err := aiProxyClient.Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	bodyBytes, _ := io.ReadAll(io.LimitReader(resp.Body, 256*1024))
	if resp.StatusCode != http.StatusOK {
		return "", fmt.Errorf("openai-compat status %d: %s", resp.StatusCode, string(bodyBytes))
	}
	var parsed struct {
		Choices []struct {
			Message struct {
				Content string `json:"content"`
			} `json:"message"`
		} `json:"choices"`
	}
	if err := json.Unmarshal(bodyBytes, &parsed); err == nil && len(parsed.Choices) > 0 {
		ans := strings.TrimSpace(parsed.Choices[0].Message.Content)
		if ans != "" {
			return ans, nil
		}
	}
	return "", fmt.Errorf("empty openai-compat response")
}

func requestAIReply(ctx context.Context, userText string, history []aiHistoryItem, userContext string) (string, error) {
	proxyURL := getAIProxyURL()
	sysPrompt := `Ты — MusicMatch Bot, умный AI-ассистент внутри приложения MusicMatch.
Отвечай строго на текущий вопрос пользователя живо, точно и кратко на русском языке (1–4 предложения).
Если пользователь задал обычный, бытовой или математический вопрос (например «2+3», «привет», «кто такой...») — просто ответь по существу (например «5») и НЕ создавай плейлисты и НЕ включай музыку.

Команды действий (пиши их ТОЛЬКО в самом конце ответа на отдельных строках и ТОЛЬКО когда пользователь в текущем сообщении прямо просит создать плейлист, включить/посоветовать трек, управлять плеером или открыть экран):
1. Создать и сразу сохранить плейлист в библиотеке пользователя (3–6 треков через точку с запятой):
[PLAYLIST: Название плейлиста | Короткое описание | Исполнитель 1 - Трек 1 ; Исполнитель 2 - Трек 2 ; Исполнитель 3 - Трек 3]
2. Включить конкретный трек сразу в плеере приложения:
[PLAY: Исполнитель - Название]
3. Посоветовать 1–3 трека карточками в чате (без автозапуска):
[TRACK: Исполнитель - Название]
4. Управлять текущим плеером (если просят паузу, продолжить, следующий, предыдущий, перемешать):
[CONTROL: pause] или [CONTROL: resume] или [CONTROL: next] или [CONTROL: prev] или [CONTROL: shuffle]
5. Отправить трек пользователю в Telegram-бот (если просят скинуть в тг/телеграм):
[TELEGRAM: Исполнитель - Название]
6. Включить трек в голосовом канале Discord (если просят поставить в дискорд):
[DISCORD: Исполнитель - Название]
7. Дать кнопку быстрого перехода на экран приложения (знакомства/плейлисты/поиск/главная/профиль):
[NAVIGATE: /playlists] (доступно: /discover, /playlists, /search, /home, /profile)

Не пиши сырой JSON или код, если об этом не просили.`

	if strings.TrimSpace(userContext) != "" {
		sysPrompt += "\n\nДанные текущего пользователя в MusicMatch:\n" + userContext
	}

	// Если AI_PROXY_URL не переопределён тестом, сначала используем прямые быстрые ключи (GROQ_API_KEY / GEMINI_API_KEY / OPENROUTER_API_KEY)
	customProxy := strings.TrimSpace(os.Getenv("AI_PROXY_URL"))
	if customProxy == "" || customProxy == defaultAIProxyURL {
		for _, groqKey := range splitAPIKeys(os.Getenv("GROQ_API_KEY")) {
			if ans, err := requestOpenAICompatibleReply(ctx, "https://api.groq.com/openai/v1/chat/completions", groqKey, "llama-3.3-70b-versatile", sysPrompt, userText, history); err == nil && ans != "" {
				return ans, nil
			}
		}
		for _, gemKey := range splitAPIKeys(os.Getenv("GEMINI_API_KEY")) {
			if ans, err := requestDirectGeminiReply(ctx, gemKey, sysPrompt, userText, history); err == nil && ans != "" {
				return ans, nil
			} else if err != nil {
				log.Printf("[AI Bot] Gemini direct key err: %v", err)
			}
		}
		for _, orKey := range splitAPIKeys(os.Getenv("OPENROUTER_API_KEY")) {
			if ans, err := requestOpenAICompatibleReply(ctx, "https://openrouter.ai/api/v1/chat/completions", orKey, "meta-llama/llama-3.3-70b-instruct:free", sysPrompt, userText, history); err == nil && ans != "" {
				return ans, nil
			}
		}
	}

	reqBody := aiProxyRequest{
		System:      sysPrompt,
		Prompt:      userText,
		History:     history,
		Temperature: 0.75,
		MaxTokens:   900,
	}

	rawJSON, err := json.Marshal(reqBody)
	if err != nil {
		return "", err
	}

	req, err := http.NewRequestWithContext(ctx, http.MethodPost, proxyURL, bytes.NewReader(rawJSON))
	if err != nil {
		return "", err
	}
	req.Header.Set("Content-Type", "application/json; charset=utf-8")
	if secret := strings.TrimSpace(os.Getenv("AI_WORKER_SECRET")); secret != "" {
		req.Header.Set("X-Worker-Secret", secret)
	}

	resp, err := aiProxyClient.Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()

	bodyBytes, err := io.ReadAll(io.LimitReader(resp.Body, 256*1024))
	if err != nil {
		return "", err
	}

	var parsed aiProxyResponse
	if err := json.Unmarshal(bodyBytes, &parsed); err != nil {
		return "", fmt.Errorf("bad AI proxy response (%d)", resp.StatusCode)
	}
	if resp.StatusCode != http.StatusOK || strings.TrimSpace(parsed.Answer) == "" {
		if parsed.Error != "" {
			return "", fmt.Errorf("AI proxy %d: %s", resp.StatusCode, parsed.Error)
		}
		return "", fmt.Errorf("AI proxy status %d", resp.StatusCode)
	}
	return strings.TrimSpace(parsed.Answer), nil
}

func resolveTrackForBot(query string) (models.Track, bool) {
	q := strings.TrimSpace(query)
	if q == "" {
		return models.Track{}, false
	}
	if localRows := db.SearchLocalTrackCatalog(q, "all", 1); len(localRows) > 0 {
		trs := catalogRowsToTracks(localRows)
		if len(trs) > 0 {
			return trs[0], true
		}
	}
	tracks, err := searchYouTubeMusic(q, 1)
	if err != nil || len(tracks) == 0 {
		tracks, err = searchSoundCloud(q, 1)
	}
	if err != nil || len(tracks) == 0 {
		return models.Track{}, false
	}
	t := tracks[0]
	if strings.TrimSpace(t.VideoID) == "" {
		t.VideoID = t.ID
	}
	return t, true
}

func trackToCardMap(t models.Track) map[string]interface{} {
	videoID := strings.TrimSpace(t.VideoID)
	if videoID == "" {
		videoID = strings.TrimSpace(t.ID)
	}
	return map[string]interface{}{
		"id":               t.ID,
		"videoId":          videoID,
		"title":            t.Title,
		"artist":           t.Artist,
		"thumbnailUrl":     t.ThumbnailURL,
		"duration_seconds": t.DurationSeconds,
		"source":           t.Source,
	}
}

func buildTrackCardPayload(t models.Track) string {
	envelope := map[string]interface{}{
		"kind":  "track",
		"track": trackToCardMap(t),
	}
	b, _ := json.Marshal(envelope)
	return "::mm_msg::" + string(b)
}

func buildActionCardPayload(action map[string]interface{}) string {
	envelope := map[string]interface{}{
		"kind":   "action",
		"action": action,
	}
	b, _ := json.Marshal(envelope)
	return "::mm_msg::" + string(b)
}

func createBotPlaylistInDB(userID string, spec *aiPlaylistSpec) (string, error) {
	if db.DB == nil || spec == nil || len(spec.TrackQueries) == 0 {
		return "", fmt.Errorf("не удалось собрать плейлист")
	}

	resolved := make([]models.Track, 0, len(spec.TrackQueries))
	seenIDs := make(map[string]struct{})
	for _, q := range spec.TrackQueries {
		tr, ok := resolveTrackForBot(q)
		if !ok {
			continue
		}
		if _, dup := seenIDs[tr.ID]; dup {
			continue
		}
		seenIDs[tr.ID] = struct{}{}
		resolved = append(resolved, tr)
	}
	if len(resolved) == 0 {
		return "", fmt.Errorf("не удалось найти подходящие треки")
	}

	palette := []string{"#7C4DFF", "#00E5FF", "#FF4081", "#5865F2", "#10B981"}
	color := palette[int(time.Now().UnixNano()%int64(len(palette)))]
	if color == "" {
		color = "#7C4DFF"
	}

	playlistID := uuid.New().String()
	now := time.Now().UTC().Format(time.RFC3339)

	tx, err := db.DB.Begin()
	if err != nil {
		return "", err
	}
	defer tx.Rollback()

	_, err = tx.Exec(
		`INSERT INTO playlists (id, user_id, name, description, cover_color, created_at, updated_at)
		 VALUES (?, ?, ?, ?, ?, ?, ?)`,
		playlistID, userID, spec.Name, spec.Description, color, now, now,
	)
	if err != nil {
		return "", err
	}

	cardTracks := make([]map[string]interface{}, 0, len(resolved))
	for idx, tr := range resolved {
		rawTrack, _ := json.Marshal(tr)
		_, _ = tx.Exec(
			`INSERT INTO playlist_tracks (playlist_id, track_id, track_json, position, added_at)
			 VALUES (?, ?, ?, ?, ?)
			 ON CONFLICT(playlist_id, track_id) DO NOTHING`,
			playlistID, tr.ID, string(rawTrack), idx+1, now,
		)
		cardTracks = append(cardTracks, trackToCardMap(tr))
	}

	if err := tx.Commit(); err != nil {
		return "", err
	}

	envelope := map[string]interface{}{
		"kind": "playlist",
		"playlist": map[string]interface{}{
			"id":          playlistID,
			"name":        spec.Name,
			"description": spec.Description,
			"cover_color": color,
			"track_count": len(cardTracks),
			"tracks":      cardTracks,
		},
	}
	b, _ := json.Marshal(envelope)
	return "::mm_msg::" + string(b), nil
}

func sendBotChatPayload(toUserID, idPrefix, payload string) {
	ChatHub.SendToUser(models.WSMessage{
		Type:      "message",
		ID:        fmt.Sprintf("%s_%d", idPrefix, time.Now().UnixNano()),
		From:      "bot",
		To:        toUserID,
		Payload:   payload,
		Timestamp: time.Now().UTC().Format(time.RFC3339),
	})
}

func executeBotTelegramAction(ctx context.Context, userID, query string) {
	chatID, _, linked := db.GetTelegramLink(userID)
	if !linked || chatID == 0 {
		sendBotChatPayload(userID, "bot_act", buildActionCardPayload(map[string]interface{}{
			"type":  "open_tab",
			"route": "/profile",
			"label": "Привязать Telegram в Профиле",
		}))
		return
	}
	tgMu.RLock()
	botToken := tgBotToken
	tgMu.RUnlock()
	if botToken == "" {
		sendBotChatPayload(userID, "bot_err", "Telegram-бот на сервере временно недоступен.")
		return
	}
	tr, ok := resolveTrackForBot(query)
	if !ok {
		sendBotChatPayload(userID, "bot_err", fmt.Sprintf("Не удалось найти трек «%s» для отправки в Telegram.", query))
		return
	}
	vid := tr.VideoID
	if vid == "" {
		vid = tr.ID
	}
	payload := telegramTrackPayload{
		VideoID:         vid,
		Title:           tr.Title,
		Artist:          tr.Artist,
		ThumbnailURL:    tr.ThumbnailURL,
		DurationSeconds: tr.DurationSeconds,
	}
	if _, _, err := deliverTrackToTelegramChat(ctx, botToken, chatID, payload); err != nil {
		sendBotChatPayload(userID, "bot_err", fmt.Sprintf("Не получилось отправить в Telegram: %v", err))
		return
	}
	sendBotChatPayload(userID, "bot_act", buildActionCardPayload(map[string]interface{}{
		"type":  "telegram_sent",
		"label": fmt.Sprintf("Отправлено в Telegram: %s — %s", tr.Artist, tr.Title),
		"track": trackToCardMap(tr),
	}))
}

func executeBotDiscordAction(ctx context.Context, userID, query string) {
	duid, _, _, _, _, linked := db.GetDiscordLink(userID)
	if !linked || duid == "" {
		sendBotChatPayload(userID, "bot_act", buildActionCardPayload(map[string]interface{}{
			"type":  "open_tab",
			"route": "/profile",
			"label": "Привязать Discord в Профиле",
		}))
		return
	}
	if !isDiscordBotOnline() {
		sendBotChatPayload(userID, "bot_err", "Discord-бот сейчас подключается, попробуй через пару секунд.")
		return
	}
	tr, ok := resolveTrackForBot(query)
	if !ok {
		sendBotChatPayload(userID, "bot_err", fmt.Sprintf("Не удалось найти трек «%s» для Discord.", query))
		return
	}
	vid := tr.VideoID
	if vid == "" {
		vid = tr.ID
	}
	playNow := true
	cmd := DiscordCommand{
		ID:            uuid.New().String(),
		Type:          "play",
		DiscordUserID: duid,
		PlayNow:       &playNow,
		Track: &DiscordTrackPayload{
			VideoID:         vid,
			Title:           tr.Title,
			Artist:          tr.Artist,
			ThumbnailURL:    tr.ThumbnailURL,
			DurationSeconds: tr.DurationSeconds,
			Source:          tr.Source,
		},
	}
	ackCtx, cancel := context.WithTimeout(ctx, discordAckTimeout)
	defer cancel()
	ack, acked, _ := enqueueDiscordCommandAndWait(ackCtx, cmd)
	if !acked || !ack.OK {
		msg := ack.Message
		if msg == "" {
			msg = "Зайди в голосовой канал Discord и попробуй ещё раз."
		}
		sendBotChatPayload(userID, "bot_err", msg)
		return
	}
	sendBotChatPayload(userID, "bot_act", buildActionCardPayload(map[string]interface{}{
		"type":  "discord_queued",
		"label": fmt.Sprintf("Играет в Discord: %s — %s", tr.Artist, tr.Title),
		"track": trackToCardMap(tr),
	}))
}

func buildSmartLocalBotReply(userText string) string {
	low := strings.ToLower(strings.TrimSpace(userText))
	src := "all"
	plTitle := "Подборка для тебя"
	plDesc := "Персональный микс из лучших треков каталога MusicMatch"
	if strings.Contains(low, "аниме") || strings.Contains(low, "опенинг") || strings.Contains(low, "anime") {
		src = "anime"
		plTitle = "Топ Аниме Опенингов"
		plDesc = "Культовые опенинги из каталога MusicMatch"
	} else if strings.Contains(low, "фонк") || strings.Contains(low, "phonk") || strings.Contains(low, "soundcloud") {
		src = "soundcloud"
		plTitle = "SoundCloud & Phonk Mix"
		plDesc = "Драйвовый фонк и электроника"
	} else if strings.Contains(low, "русск") || strings.Contains(low, "вк") || strings.Contains(low, "vk") {
		src = "vk"
		plTitle = "Русские Хиты"
		plDesc = "Топ-чарт русскоязычных треков"
	}

	rows := db.GetCatalogTracksBySource(src, 30)
	if len(rows) >= 5 && (strings.Contains(low, "плейлист") || strings.Contains(low, "собери") || strings.Contains(low, "подборк")) {
		offset := int(time.Now().Unix() % int64(len(rows)-4))
		if offset < 0 {
			offset = 0
		}
		var items []string
		for i := offset; i < len(rows) && len(items) < 5; i++ {
			r := rows[i]
			items = append(items, fmt.Sprintf("%s - %s", r.Artist, cleanTitleForAudioSearch(r.Title)))
		}
		return fmt.Sprintf("Собрал для тебя свежий плейлист «%s» из 5 треков и сохранил в библиотеку!\n[PLAYLIST: %s | %s | %s]",
			plTitle, plTitle, plDesc, strings.Join(items, " ; "))
	}

	if len(rows) >= 3 && (strings.Contains(low, "посоветуй") || strings.Contains(low, "трек") || strings.Contains(low, "музык") || strings.Contains(low, "песн")) {
		offset := int(time.Now().Unix() % int64(len(rows)-2))
		return fmt.Sprintf("Вот отличные треки под твоё настроение:\n[TRACK: %s - %s]\n[TRACK: %s - %s]\n[TRACK: %s - %s]",
			rows[offset].Artist, cleanTitleForAudioSearch(rows[offset].Title),
			rows[offset+1].Artist, cleanTitleForAudioSearch(rows[offset+1].Title),
			rows[offset+2].Artist, cleanTitleForAudioSearch(rows[offset+2].Title))
	}

	return getBotReply(userText)
}

func handleBotMessage(senderID, rawPayload string) {
	userText := extractPlainChatText(rawPayload)
	if userText == "" {
		return
	}

	sendTyping := func(active bool) {
		ChatHub.SendToUser(models.WSMessage{
			Type:     "typing",
			From:     "bot",
			To:       senderID,
			IsTyping: active,
		})
	}

	// Показываем и периодически продлеваем индикатор «печатает...», пока ИИ ищет треки/создаёт плейлист
	sendTyping(true)
	stopTyping := make(chan struct{})
	go func() {
		ticker := time.NewTicker(3 * time.Second)
		defer ticker.Stop()
		for {
			select {
			case <-stopTyping:
				return
			case <-ticker.C:
				sendTyping(true)
			}
		}
	}()
	defer func() {
		close(stopTyping)
		sendTyping(false)
	}()

	history := loadBotChatHistory(senderID, 8)
	userCtx := loadUserMusicContext(senderID)

	ctx, cancel := context.WithTimeout(context.Background(), 40*time.Second)
	defer cancel()

	reply, err := requestAIReply(ctx, userText, history, userCtx)
	if err != nil {
		log.Printf("[AI Bot] fallback для %s: %v", senderID, err)
		reply = buildSmartLocalBotReply(userText)
	}

	directives := parseAIDirectives(reply)
	if directives.CleanText != "" {
		sendBotChatPayload(senderID, "bot", directives.CleanText)
	}

	// 1. Создание реального плейлиста в профиле пользователя + карточка в чат
	if directives.Playlist != nil {
		if plPayload, plErr := createBotPlaylistInDB(senderID, directives.Playlist); plErr == nil {
			sendBotChatPayload(senderID, "bot_pl", plPayload)
		} else {
			log.Printf("[AI Bot] ошибка создания плейлиста для %s: %v", senderID, plErr)
		}
	}

	// 2. Автозапуск конкретного трека в плеере приложения
	if directives.PlayQuery != "" {
		if tr, ok := resolveTrackForBot(directives.PlayQuery); ok {
			sendBotChatPayload(senderID, "bot_play", buildActionCardPayload(map[string]interface{}{
				"type":  "play_track",
				"label": fmt.Sprintf("Включаю: %s — %s", tr.Artist, tr.Title),
				"track": trackToCardMap(tr),
			}))
		}
	}

	// 3. Команда управления плеером
	if directives.ControlCmd != "" {
		labels := map[string]string{
			"pause":   "Пауза в плеере",
			"resume":  "Продолжаем воспроизведение",
			"next":    "Следующий трек",
			"prev":    "Предыдущий трек",
			"shuffle": "Перемешиваем очередь",
		}
		sendBotChatPayload(senderID, "bot_ctrl", buildActionCardPayload(map[string]interface{}{
			"type":    "player_control",
			"command": directives.ControlCmd,
			"label":   labels[directives.ControlCmd],
		}))
	}

	// 4. Карточки рекомендованных треков
	for _, q := range directives.TrackQueries {
		if tr, ok := resolveTrackForBot(q); ok {
			sendBotChatPayload(senderID, "bot_trk", buildTrackCardPayload(tr))
		}
	}

	// 5. Прямая доставка трека в Telegram-бот
	if directives.TelegramQuery != "" {
		executeBotTelegramAction(ctx, senderID, directives.TelegramQuery)
	}

	// 6. Прямой запуск трека в голосовом канале Discord
	if directives.DiscordQuery != "" {
		executeBotDiscordAction(ctx, senderID, directives.DiscordQuery)
	}

	// 7. Кнопка перехода в нужный экран приложения
	if directives.NavigateRoute != "" {
		navLabels := map[string]string{
			"/playlists": "Открыть «Плейлисты»",
			"/discover":  "Открыть «Знакомства»",
			"/search":    "Открыть «Поиск»",
			"/home":      "Открыть «Главную»",
			"/profile":   "Открыть «Профиль»",
		}
		sendBotChatPayload(senderID, "bot_nav", buildActionCardPayload(map[string]interface{}{
			"type":  "open_tab",
			"route": directives.NavigateRoute,
			"label": navLabels[directives.NavigateRoute],
		}))
	}
}
