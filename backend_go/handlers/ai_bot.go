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
)

const defaultAIProxyURL = "https://ai-proxy.iehsbsbjisjshbb.workers.dev/"

var (
	aiProxyClient   = &http.Client{Timeout: 35 * time.Second}
	trackMarkerRe   = regexp.MustCompile(`(?i)\[TRACK:\s*([^\]]+)\]`)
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
	}
	if err := json.Unmarshal([]byte(strings.TrimPrefix(trimmed, prefix)), &env); err != nil {
		return trimmed
	}
	if env.Kind == "track" && env.Track != nil {
		label := strings.TrimSpace(env.Track.Artist + " — " + env.Track.Title)
		if env.Text != "" {
			return env.Text + " (трек: " + label + ")"
		}
		return "Пользователь прислал трек: " + label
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
		plain := extractPlainChatText(payload)
		if plain == "" || strings.HasPrefix(payload, "::mm_msg::{\"kind\":\"track\"") {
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
	// Разворачиваем в хронологический порядок
	out := make([]aiHistoryItem, 0, len(rev))
	for i := len(rev) - 1; i >= 0; i-- {
		out = append(out, rev[i])
	}
	return out
}

func parseAITrackMarkers(raw string) (cleanText string, queries []string) {
	matches := trackMarkerRe.FindAllStringSubmatch(raw, -1)
	seen := make(map[string]struct{})
	for _, m := range matches {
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
		queries = append(queries, q)
		if len(queries) >= 2 {
			break
		}
	}
	cleanText = strings.TrimSpace(trackMarkerRe.ReplaceAllString(raw, ""))
	return cleanText, queries
}

func requestAIReply(ctx context.Context, userText string, history []aiHistoryItem) (string, error) {
	proxyURL := getAIProxyURL()
	reqBody := aiProxyRequest{
		System: `Ты — MusicMatch Bot, дружелюбный и разбирающийся в музыке AI-ассистент внутри мессенджера и музыкального плеера MusicMatch.
Отвечай кратко, живо и по делу на русском языке (обычно 1–4 предложения).
Ты можешь рекомендовать музыку под настроение, обсуждать жанры и артистов, помогать с функциями MusicMatch (плеер, плейлисты, Telegram-бот, голосовой Discord-бот, подбор пар по музыкальным вкусам).
ВАЖНО: Если пользователь просит посоветовать, найти или включить конкретную песню/трек/подборку, в самом конце ответа добавь 1–2 строки строго в формате:
[TRACK: Исполнитель - Название]
Не пиши лишний код или JSON, если об этом не просили.`,
		Prompt:      userText,
		History:     history,
		Temperature: 0.75,
		MaxTokens:   600,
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

func buildTrackCardPayload(t models.Track) string {
	videoID := strings.TrimSpace(t.VideoID)
	if videoID == "" {
		videoID = strings.TrimSpace(t.ID)
	}
	envelope := map[string]interface{}{
		"kind": "track",
		"track": map[string]interface{}{
			"id":               t.ID,
			"videoId":          videoID,
			"title":            t.Title,
			"artist":           t.Artist,
			"thumbnailUrl":     t.ThumbnailURL,
			"duration_seconds": t.DurationSeconds,
			"source":           t.Source,
		},
	}
	b, _ := json.Marshal(envelope)
	return "::mm_msg::" + string(b)
}

func handleBotMessage(senderID, rawPayload string) {
	userText := extractPlainChatText(rawPayload)
	if userText == "" {
		return
	}

	// Показываем пользователю индикатор «печатает...»
	ChatHub.SendToUser(models.WSMessage{
		Type:     "typing",
		From:     "bot",
		To:       senderID,
		IsTyping: true,
	})
	defer ChatHub.SendToUser(models.WSMessage{
		Type:     "typing",
		From:     "bot",
		To:       senderID,
		IsTyping: false,
	})

	history := loadBotChatHistory(senderID, 8)
	ctx, cancel := context.WithTimeout(context.Background(), 35*time.Second)
	defer cancel()

	reply, err := requestAIReply(ctx, userText, history)
	if err != nil {
		log.Printf("[AI Bot] fallback для %s: %v", senderID, err)
		reply = getBotReply(userText)
	}

	cleanText, trackQueries := parseAITrackMarkers(reply)
	if cleanText != "" {
		ChatHub.SendToUser(models.WSMessage{
			Type:      "message",
			ID:        fmt.Sprintf("bot_%d", time.Now().UnixNano()),
			From:      "bot",
			To:        senderID,
			Payload:   cleanText,
			Timestamp: time.Now().UTC().Format(time.RFC3339),
		})
	}

	// Если ИИ порекомендовал конкретные треки — прикрепляем живые карточки MusicMatch
	for _, q := range trackQueries {
		tracks, sErr := searchYouTubeMusic(q, 1)
		if sErr != nil || len(tracks) == 0 {
			tracks, sErr = searchSoundCloud(q, 1)
		}
		if sErr != nil || len(tracks) == 0 {
			continue
		}
		ChatHub.SendToUser(models.WSMessage{
			Type:      "message",
			ID:        fmt.Sprintf("bot_trk_%d", time.Now().UnixNano()),
			From:      "bot",
			To:        senderID,
			Payload:   buildTrackCardPayload(tracks[0]),
			Timestamp: time.Now().UTC().Format(time.RFC3339),
		})
	}
}
