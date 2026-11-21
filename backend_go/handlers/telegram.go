package handlers

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"html"
	"io"
	"log"
	"mime/multipart"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"

	"musicmatch-backend/db"
)

const (
	maxTelegramAudioBytes     = 49 << 20 // 49 МБ (лимит Telegram Bot API — 50 МБ)
	maxTelegramThumbInputByte = 2 << 20  // 2 МБ для скачивания исходной обложки
	maxTelegramThumbBytes     = 200 << 10
	defaultPublicAppURL       = "https://musicmatch.gribocekgrib810.workers.dev"
)

type telegramTrackPayload struct {
	VideoID         string `json:"video_id"`
	Title           string `json:"title"`
	Artist          string `json:"artist"`
	ThumbnailURL    string `json:"thumbnail_url"`
	DurationSeconds int    `json:"duration_seconds"`
}

type tgCachedSearchItem struct {
	track     telegramTrackPayload
	expiresAt time.Time
}

var (
	tgMu          sync.RWMutex
	tgBotToken    string
	tgBotUsername string
	tgAPIBaseURL  = "https://api.telegram.org"

	tgSearchMu    sync.RWMutex
	tgSearchCache = make(map[string]tgCachedSearchItem)
)

func telegramBotURL(token, method string) string {
	tgMu.RLock()
	base := tgAPIBaseURL
	tgMu.RUnlock()
	return fmt.Sprintf("%s/bot%s/%s", strings.TrimRight(base, "/"), token, method)
}

func getPublicAppURL() string {
	u := strings.TrimSpace(os.Getenv("APP_PUBLIC_URL"))
	if u == "" {
		return defaultPublicAppURL
	}
	return strings.TrimRight(u, "/")
}

// InitTelegramBot инициализирует Telegram-бота (getMe + setMyCommands + long polling)
func InitTelegramBot(ctx context.Context) {
	token := strings.TrimSpace(os.Getenv("TELEGRAM_BOT_TOKEN"))
	if token == "" {
		log.Println("[Telegram] TELEGRAM_BOT_TOKEN не задан, бот отключен")
		return
	}

	tgMu.Lock()
	tgBotToken = token
	tgMu.Unlock()

	go func() {
		client := &http.Client{Timeout: 10 * time.Second}
		for attempt := 1; attempt <= 5; attempt++ {
			if ctx.Err() != nil {
				return
			}
			req, _ := http.NewRequestWithContext(ctx, http.MethodGet, telegramBotURL(token, "getMe"), nil)
			resp, err := client.Do(req)
			if err == nil {
				var me struct {
					OK     bool `json:"ok"`
					Result struct {
						Username string `json:"username"`
					} `json:"result"`
				}
				decErr := json.NewDecoder(resp.Body).Decode(&me)
				resp.Body.Close()
				if decErr == nil && me.OK && me.Result.Username != "" {
					tgMu.Lock()
					tgBotUsername = me.Result.Username
					tgMu.Unlock()
					log.Printf("[Telegram] Бот @%s запущен и готов к привязке аккаунтов", me.Result.Username)
					break
				}
			} else {
				log.Printf("[Telegram] Попытка %d getMe не удалась: %v", attempt, err)
			}
			select {
			case <-ctx.Done():
				return
			case <-time.After(3 * time.Second):
			}
		}

		// Сбрасываем возможный старый webhook, чтобы работал getUpdates
		delReq, _ := http.NewRequestWithContext(ctx, http.MethodGet, telegramBotURL(token, "deleteWebhook"), nil)
		if delResp, err := client.Do(delReq); err == nil {
			delResp.Body.Close()
		}

		registerTelegramCommands(ctx, token)
		pollTelegramUpdates(ctx, token)
	}()
}

func callTelegramPostJSON(ctx context.Context, token, method string, payload interface{}) {
	body, _ := json.Marshal(payload)
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, telegramBotURL(token, method), bytes.NewReader(body))
	if err != nil {
		return
	}
	req.Header.Set("Content-Type", "application/json")
	client := &http.Client{Timeout: 8 * time.Second}
	if resp, err := client.Do(req); err == nil {
		resp.Body.Close()
	}
}

func registerTelegramCommands(ctx context.Context, token string) {
	// 1. Официальное меню команд
	callTelegramPostJSON(ctx, token, "setMyCommands", map[string]interface{}{
		"commands": []map[string]string{
			{"command": "start", "description": "Главное меню и статус аккаунта"},
			{"command": "playlists", "description": "Мои плейлисты MusicMatch"},
			{"command": "likes", "description": "Мои любимые треки"},
			{"command": "anime", "description": "Подборка аниме-опенингов"},
			{"command": "search", "description": "Найти и скачать трек"},
			{"command": "status", "description": "Статус профиля и базы треков"},
			{"command": "help", "description": "Справка по официальному боту"},
			{"command": "unlink", "description": "Отвязать аккаунт MusicMatch"},
		},
	})

	// 2. Официальный профиль и описание бота
	callTelegramPostJSON(ctx, token, "setMyName", map[string]string{
		"name": "MusicMatch • Official",
	})
	callTelegramPostJSON(ctx, token, "setMyShortDescription", map[string]string{
		"short_description": "🎧 Официальный бот MusicMatch — поиск музыки, аниме-опенингов, синхронизация плейлистов и мгновенная загрузка треков.",
	})
	callTelegramPostJSON(ctx, token, "setMyDescription", map[string]string{
		"description": "🎧 MusicMatch • Official Bot\n\n" +
			"• Мгновенный поиск и загрузка музыки в высоком качестве (.m4a)\n" +
			"• Синхронизация ваших плейлистов и «Любимых» треков с сайтом\n" +
			"• Специальный каталог аниме-опенингов и чартов VK / Spotify / SoundCloud\n\n" +
			"Нажмите «Запустить», чтобы начать.",
	})
}

func getTelegramConfig() (token string, username string) {
	tgMu.RLock()
	defer tgMu.RUnlock()
	return tgBotToken, tgBotUsername
}

func pollTelegramUpdates(ctx context.Context, token string) {
	client := &http.Client{Timeout: 35 * time.Second}
	var offset int64 = 0

	for {
		if ctx.Err() != nil {
			return
		}
		url := fmt.Sprintf("%s?timeout=25&offset=%d&allowed_updates=%s",
			telegramBotURL(token, "getUpdates"), offset, `["message","callback_query"]`)
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
		if err != nil {
			return
		}
		resp, err := client.Do(req)
		if err != nil {
			if ctx.Err() != nil {
				return
			}
			select {
			case <-ctx.Done():
				return
			case <-time.After(5 * time.Second):
			}
			continue
		}

		var upd struct {
			OK     bool `json:"ok"`
			Result []struct {
				UpdateID int64 `json:"update_id"`
				Message  *struct {
					Chat struct {
						ID int64 `json:"id"`
					} `json:"chat"`
					From *struct {
						Username string `json:"username"`
					} `json:"from"`
					Text string `json:"text"`
				} `json:"message"`
				CallbackQuery *struct {
					ID      string `json:"id"`
					Data    string `json:"data"`
					Message *struct {
						Chat struct {
							ID int64 `json:"id"`
						} `json:"chat"`
					} `json:"message"`
				} `json:"callback_query"`
			} `json:"result"`
		}

		decErr := json.NewDecoder(resp.Body).Decode(&upd)
		resp.Body.Close()
		if decErr != nil || !upd.OK {
			select {
			case <-ctx.Done():
				return
			case <-time.After(3 * time.Second):
			}
			continue
		}

		for _, u := range upd.Result {
			if u.UpdateID >= offset {
				offset = u.UpdateID + 1
			}
			if u.CallbackQuery != nil {
				cb := u.CallbackQuery
				if cb.Message != nil {
					chatID := cb.Message.Chat.ID
					switch {
					case strings.HasPrefix(cb.Data, "dl:"):
						videoID := strings.TrimSpace(strings.TrimPrefix(cb.Data, "dl:"))
						answerTelegramCallbackQuery(token, cb.ID, "⏳ Отправляю аудио...")
						if videoID != "" {
							go handleTelegramCallbackDownload(ctx, token, chatID, videoID)
						}
					case strings.HasPrefix(cb.Data, "cmd:"):
						cmd := strings.TrimSpace(strings.TrimPrefix(cb.Data, "cmd:"))
						answerTelegramCallbackQuery(token, cb.ID, "")
						handleTelegramMessage(ctx, token, chatID, "", "/"+cmd)
					case strings.HasPrefix(cb.Data, "pl:"):
						plID := strings.TrimSpace(strings.TrimPrefix(cb.Data, "pl:"))
						answerTelegramCallbackQuery(token, cb.ID, "🎶 Запускаю отправку плейлиста...")
						if plID != "" {
							go handleTelegramSendPlaylistByID(ctx, token, chatID, plID)
						}
					default:
						answerTelegramCallbackQuery(token, cb.ID, "")
					}
				} else {
					answerTelegramCallbackQuery(token, cb.ID, "")
				}
				continue
			}

			if u.Message == nil {
				continue
			}
			text := strings.TrimSpace(u.Message.Text)
			if text == "" {
				continue
			}
			chatID := u.Message.Chat.ID
			tgUser := ""
			if u.Message.From != nil {
				tgUser = strings.TrimSpace(u.Message.From.Username)
			}

			handleTelegramMessage(ctx, token, chatID, tgUser, text)
		}
	}
}

func handleTelegramMessage(ctx context.Context, token string, chatID int64, tgUser, text string) {
	openAppMarkup := buildOpenAppMarkup()

	switch {
	case strings.HasPrefix(text, "/start"):
		parts := strings.Fields(text)
		if len(parts) >= 2 {
			linkToken := strings.TrimSpace(parts[1])
			if userID, ok := db.ConsumeTelegramLinkToken(linkToken); ok {
				if err := db.SaveTelegramLink(userID, chatID, tgUser); err == nil {
					accName := html.EscapeString(db.GetUsernameByID(userID))
					label := ""
					if accName != "" {
						label = fmt.Sprintf(" (<b>@%s</b>)", accName)
					}
					sendTelegramHTMLMessage(token, chatID,
						fmt.Sprintf("🛡 <b>MusicMatch • Official</b>\n\n"+
							"✅ <b>Аккаунт%s успешно привязан!</b>\n\n"+
							"<blockquote>Теперь ваш профиль синхронизирован с официальным ботом:</blockquote>\n"+
							"• Нажимайте <b>«Отправить в Telegram»</b> на сайте или в приложении\n"+
							"• Открывайте свои плейлисты и любимые треки кнопками ниже\n"+
							"• Пишите название любого трека прямо в этот чат — пришлю аудиофайл с обложкой", label),
						openAppMarkup,
					)
				} else {
					sendTelegramHTMLMessage(token, chatID, "❌ Не удалось сохранить привязку. Попробуйте ещё раз из профиля MusicMatch.", nil)
				}
			} else {
				sendTelegramHTMLMessage(token, chatID, "⏳ Ссылка устарела или уже использована.\nОткройте <b>Профиль</b> в MusicMatch и нажмите <b>«Привязать Telegram»</b> заново.", openAppMarkup)
			}
			return
		}
		if _, accUser, _, ok := db.GetTelegramLinkByChatID(chatID); ok {
			sendTelegramHTMLMessage(token, chatID,
				fmt.Sprintf("🛡 <b>MusicMatch • Official</b>\n"+
					"● Статус: <b>Подключён</b> (<code>@%s</code>)\n\n"+
					"<blockquote>Напишите название любого трека или выберите раздел в меню ниже:</blockquote>", html.EscapeString(accUser)),
				openAppMarkup,
			)
		} else {
			sendTelegramHTMLMessage(token, chatID,
				"🛡 <b>MusicMatch • Official</b>\n"+
					"● Статус: <b>Ожидает привязки</b>\n\n"+
					"<blockquote>Откройте <b>Профиль → Привязать Telegram</b> в приложении MusicMatch, чтобы синхронизировать плейлисты и любимые треки.</blockquote>\n\n"+
					"Также вы уже сейчас можете написать сюда название любой песни — я найду и пришлю файл.",
				openAppMarkup,
			)
		}

	case text == "/playlists" || strings.HasPrefix(text, "/playlists@"):
		handleTelegramPlaylistsMenu(token, chatID)

	case text == "/likes" || strings.HasPrefix(text, "/likes@"):
		handleTelegramLikesMenu(token, chatID)

	case text == "/anime" || strings.HasPrefix(text, "/anime@"):
		handleTelegramAnimeMenu(token, chatID)

	case text == "/status" || strings.HasPrefix(text, "/status@"):
		totalTracks, cachedTracks := db.GetCatalogStats()
		if _, accUser, linkedAt, ok := db.GetTelegramLinkByChatID(chatID); ok {
			sendTelegramHTMLMessage(token, chatID,
				fmt.Sprintf("🛡 <b>MusicMatch • Статус сервиса</b>\n\n"+
					"• Аккаунт: <b>@%s</b> (● Подключён)\n"+
					"• Дата привязки: <code>%s</code>\n"+
					"• База треков: <code>%d</code> (в быстром кэше: <code>%d</code>)",
					html.EscapeString(accUser), html.EscapeString(linkedAt), totalTracks, cachedTracks),
				openAppMarkup,
			)
		} else {
			sendTelegramHTMLMessage(token, chatID,
				fmt.Sprintf("🛡 <b>MusicMatch • Статус сервиса</b>\n\n"+
					"• Аккаунт: <b>Не привязан</b>\n"+
					"• База треков: <code>%d</code> (в быстром кэше: <code>%d</code>)\n\n"+
					"Откройте <b>Профиль → Привязать Telegram</b> в приложении.", totalTracks, cachedTracks),
				openAppMarkup,
			)
		}

	case text == "/unlink" || strings.HasPrefix(text, "/unlink@"):
		_ = db.DeleteTelegramLinkByChatID(chatID)
		sendTelegramHTMLMessage(token, chatID, "🔌 Аккаунт MusicMatch отвязан от этого Telegram.", openAppMarkup)

	case text == "/help" || strings.HasPrefix(text, "/help@"):
		sendTelegramHTMLMessage(token, chatID,
			"🛡 <b>MusicMatch • Official Bot — Справка</b>\n\n"+
				"<b>Доступные команды:</b>\n"+
				"• /playlists — ваши плейлисты с отправкой в 1 клик\n"+
				"• /likes — ваши любимые треки\n"+
				"• /anime — подборка аниме-опенингов\n"+
				"• /search <i>название</i> — поиск и загрузка трека\n"+
				"• /status — статус аккаунта и базы треков\n"+
				"• /unlink — отвязать аккаунт\n\n"+
				"<i>Совет: можно просто написать название песни или исполнителя без команд.</i>",
			openAppMarkup,
		)

	case strings.HasPrefix(text, "/search"):
		query := strings.TrimSpace(strings.TrimPrefix(text, "/search"))
		if strings.HasPrefix(query, "@") {
			if idx := strings.IndexByte(query, ' '); idx != -1 {
				query = strings.TrimSpace(query[idx+1:])
			} else {
				query = ""
			}
		}
		if len(query) < 2 {
			sendTelegramMessage(token, chatID, "Укажите название трека или исполнителя после команды. Например:\n/search The Weeknd Blinding Lights", nil)
			return
		}
		go handleTelegramSearch(token, chatID, query)

	default:
		if strings.HasPrefix(text, "/") {
			sendTelegramMessage(token, chatID, "Неизвестная команда. Используйте /help или просто напишите название трека.", nil)
			return
		}
		if len([]rune(text)) >= 2 && len([]rune(text)) <= 100 {
			go handleTelegramSearch(token, chatID, text)
		}
	}
}

func handleTelegramSearch(token string, chatID int64, query string) {
	tracks, err := searchMusicWithSource(query, "all", 5)
	if err != nil || len(tracks) == 0 {
		sendTelegramMessage(token, chatID, fmt.Sprintf("По запросу «%s» ничего не найдено 😔", query), nil)
		return
	}

	var rows [][]map[string]string
	now := time.Now()
	tgSearchMu.Lock()
	for k, v := range tgSearchCache {
		if now.After(v.expiresAt) {
			delete(tgSearchCache, k)
		}
	}
	for _, t := range tracks {
		vid := strings.TrimSpace(t.VideoID)
		if vid == "" {
			vid = strings.TrimSpace(t.ID)
		}
		if vid == "" {
			continue
		}
		tgSearchCache[vid] = tgCachedSearchItem{
			track: telegramTrackPayload{
				VideoID:         vid,
				Title:           t.Title,
				Artist:          t.Artist,
				ThumbnailURL:    t.ThumbnailURL,
				DurationSeconds: t.DurationSeconds,
			},
			expiresAt: now.Add(30 * time.Minute),
		}
		durStr := ""
		if t.DurationSeconds > 0 {
			durStr = fmt.Sprintf(" (%d:%02d)", t.DurationSeconds/60, t.DurationSeconds%60)
		}
		label := fmt.Sprintf("🎵 %s — %s%s", t.Artist, t.Title, durStr)
		if len([]rune(label)) > 58 {
			runes := []rune(label)
			label = string(runes[:55]) + "..."
		}
		rows = append(rows, []map[string]string{
			{
				"text":          label,
				"callback_data": "dl:" + vid,
			},
		})
		if len(rows) >= 5 {
			break
		}
	}
	tgSearchMu.Unlock()

	if len(rows) == 0 {
		sendTelegramMessage(token, chatID, fmt.Sprintf("По запросу «%s» ничего не найдено 😔", query), nil)
		return
	}

	markup := map[string]interface{}{
		"inline_keyboard": rows,
	}
	sendTelegramMessage(token, chatID, fmt.Sprintf("🔎 Результаты по запросу «%s»:\nНажмите на трек, чтобы получить файл:", query), markup)
}

func handleTelegramCallbackDownload(ctx context.Context, token string, chatID int64, videoID string) {
	tgSearchMu.RLock()
	cached, ok := tgSearchCache[videoID]
	tgSearchMu.RUnlock()

	payload := telegramTrackPayload{
		VideoID: videoID,
		Title:   "Трек",
	}
	if ok && time.Now().Before(cached.expiresAt) {
		payload = cached.track
	}

	if _, _, err := deliverTrackToTelegramChat(ctx, token, chatID, payload); err != nil {
		sendTelegramMessage(token, chatID, "❌ "+err.Error(), nil)
	}
}

func buildOpenAppMarkup() map[string]interface{} {
	return map[string]interface{}{
		"inline_keyboard": [][]map[string]string{
			{
				{
					"text": "🎧 Открыть MusicMatch",
					"url":  getPublicAppURL(),
				},
			},
			{
				{"text": "🎵 Мои плейлисты", "callback_data": "cmd:playlists"},
				{"text": "❤️ Любимые", "callback_data": "cmd:likes"},
			},
			{
				{"text": "🎌 Аниме Опенинги", "callback_data": "cmd:anime"},
				{"text": "📊 Статус базы", "callback_data": "cmd:status"},
			},
		},
	}
}

func sendTelegramHTMLMessage(token string, chatID int64, htmlText string, replyMarkup interface{}) {
	payload := map[string]interface{}{
		"chat_id":    chatID,
		"text":       htmlText,
		"parse_mode": "HTML",
	}
	if replyMarkup != nil {
		payload["reply_markup"] = replyMarkup
	}
	body, _ := json.Marshal(payload)
	client := &http.Client{Timeout: 10 * time.Second}
	resp, err := client.Post(
		telegramBotURL(token, "sendMessage"),
		"application/json",
		bytes.NewReader(body),
	)
	if err == nil {
		resp.Body.Close()
	}
}

func handleTelegramPlaylistsMenu(token string, chatID int64) {
	userID, _, _, ok := db.GetTelegramLinkByChatID(chatID)
	if !ok || userID == "" {
		sendTelegramHTMLMessage(token, chatID, "ℹ️ Сначала привяжите аккаунт в приложении: <b>Профиль → Привязать Telegram</b>.", buildOpenAppMarkup())
		return
	}
	if db.DB == nil {
		return
	}
	rows, err := db.DB.Query(`SELECT id, name FROM playlists WHERE user_id = ? ORDER BY updated_at DESC LIMIT 8`, userID)
	if err != nil {
		sendTelegramHTMLMessage(token, chatID, "⚠️ Не удалось загрузить плейлисты.", nil)
		return
	}
	type plRow struct {
		id   string
		name string
	}
	var list []plRow
	for rows.Next() {
		var r plRow
		if rows.Scan(&r.id, &r.name) == nil && r.id != "" {
			list = append(list, r)
		}
	}
	rows.Close()

	if len(list) == 0 {
		sendTelegramHTMLMessage(token, chatID, "🎵 У вас пока нет сохранённых плейлистов.\nПопросите AI-бота на сайте собрать подборку или создайте свой плейлист!", buildOpenAppMarkup())
		return
	}

	var kb [][]map[string]string
	for _, pl := range list {
		cnt := len(loadPlaylistTracks(pl.id))
		label := fmt.Sprintf("📥 %s (%d трек.)", pl.name, cnt)
		if len([]rune(label)) > 52 {
			runes := []rune(label)
			label = string(runes[:49]) + "..."
		}
		kb = append(kb, []map[string]string{
			{"text": label, "callback_data": "pl:" + pl.id},
		})
	}
	sendTelegramHTMLMessage(token, chatID, "🎵 <b>Ваши плейлисты MusicMatch</b>\nВыберите плейлист, чтобы получить треки сюда:", map[string]interface{}{
		"inline_keyboard": kb,
	})
}

func handleTelegramSendPlaylistByID(ctx context.Context, token string, chatID int64, playlistID string) {
	userID, _, _, ok := db.GetTelegramLinkByChatID(chatID)
	if !ok || userID == "" {
		sendTelegramHTMLMessage(token, chatID, "ℹ️ Аккаунт не привязан.", nil)
		return
	}
	pl, owned := loadOwnedPlaylist(playlistID, userID)
	if !owned || pl == nil || len(pl.Tracks) == 0 {
		sendTelegramHTMLMessage(token, chatID, "⚠️ Плейлист не найден или пуст.", nil)
		return
	}
	var items []telegramTrackPayload
	for _, t := range pl.Tracks {
		vid := strings.TrimSpace(t.VideoID)
		if vid == "" {
			vid = strings.TrimSpace(t.ID)
		}
		if vid == "" {
			continue
		}
		items = append(items, telegramTrackPayload{
			VideoID:         vid,
			Title:           t.Title,
			Artist:          t.Artist,
			ThumbnailURL:    t.ThumbnailURL,
			DurationSeconds: t.DurationSeconds,
		})
		if len(items) >= 10 {
			break
		}
	}
	if len(items) == 0 {
		return
	}
	sendTelegramHTMLMessage(token, chatID, fmt.Sprintf("🎶 Плейлист <b>«%s»</b> (%d трек.): начинаю отправку...", html.EscapeString(pl.Name), len(items)), nil)
	sent := 0
	for _, item := range items {
		if _, _, err := deliverTrackToTelegramChat(ctx, token, chatID, item); err == nil {
			sent++
		}
		time.Sleep(500 * time.Millisecond)
	}
	if sent == 0 {
		sendTelegramHTMLMessage(token, chatID, fmt.Sprintf("⚠️ Не удалось отправить треки из «%s».", html.EscapeString(pl.Name)), nil)
	}
}

func handleTelegramLikesMenu(token string, chatID int64) {
	userID, _, _, ok := db.GetTelegramLinkByChatID(chatID)
	if !ok || userID == "" {
		sendTelegramHTMLMessage(token, chatID, "ℹ️ Сначала привяжите аккаунт в приложении: <b>Профиль → Привязать Telegram</b>.", buildOpenAppMarkup())
		return
	}
	if db.DB == nil {
		return
	}
	rows, err := db.DB.Query(`SELECT track_json FROM liked_tracks WHERE user_id = ? ORDER BY created_at DESC LIMIT 6`, userID)
	if err != nil {
		return
	}
	var items []telegramTrackPayload
	for rows.Next() {
		var raw string
		if rows.Scan(&raw) == nil {
			var t struct {
				ID              string `json:"id"`
				VideoID         string `json:"videoId"`
				Title           string `json:"title"`
				Artist          string `json:"artist"`
				ThumbnailURL    string `json:"thumbnailUrl"`
				DurationSeconds int    `json:"duration_seconds"`
			}
			if json.Unmarshal([]byte(raw), &t) == nil {
				vid := strings.TrimSpace(t.VideoID)
				if vid == "" {
					vid = strings.TrimSpace(t.ID)
				}
				if vid != "" {
					items = append(items, telegramTrackPayload{
						VideoID:         vid,
						Title:           t.Title,
						Artist:          t.Artist,
						ThumbnailURL:    t.ThumbnailURL,
						DurationSeconds: t.DurationSeconds,
					})
				}
			}
		}
	}
	rows.Close()

	if len(items) == 0 {
		sendTelegramHTMLMessage(token, chatID, "❤️ В «Любимых» пока пусто. Поставьте ❤️ понравившимся трекам на сайте!", buildOpenAppMarkup())
		return
	}

	var kb [][]map[string]string
	now := time.Now()
	tgSearchMu.Lock()
	for _, it := range items {
		tgSearchCache[it.VideoID] = tgCachedSearchItem{track: it, expiresAt: now.Add(30 * time.Minute)}
		label := fmt.Sprintf("❤️ %s — %s", it.Artist, it.Title)
		if len([]rune(label)) > 55 {
			runes := []rune(label)
			label = string(runes[:52]) + "..."
		}
		kb = append(kb, []map[string]string{{"text": label, "callback_data": "dl:" + it.VideoID}})
	}
	tgSearchMu.Unlock()

	sendTelegramHTMLMessage(token, chatID, "❤️ <b>Ваши любимые треки</b>\nНажмите на трек для загрузки:", map[string]interface{}{
		"inline_keyboard": kb,
	})
}

func handleTelegramAnimeMenu(token string, chatID int64) {
	rows := db.GetCatalogTracksBySource("anime", 6)
	if len(rows) == 0 {
		sendTelegramHTMLMessage(token, chatID, "🎌 Каталог аниме-опенингов сейчас обновляется, попробуйте через минуту.", nil)
		return
	}
	var kb [][]map[string]string
	now := time.Now()
	tgSearchMu.Lock()
	for _, r := range rows {
		it := telegramTrackPayload{
			VideoID:         r.VideoID,
			Title:           r.Title,
			Artist:          r.Artist,
			ThumbnailURL:    r.ThumbnailURL,
			DurationSeconds: r.DurationSeconds,
		}
		tgSearchCache[r.VideoID] = tgCachedSearchItem{track: it, expiresAt: now.Add(30 * time.Minute)}
		label := fmt.Sprintf("🎌 %s — %s", r.Artist, r.Title)
		if len([]rune(label)) > 55 {
			runes := []rune(label)
			label = string(runes[:52]) + "..."
		}
		kb = append(kb, []map[string]string{{"text": label, "callback_data": "dl:" + r.VideoID}})
	}
	tgSearchMu.Unlock()

	sendTelegramHTMLMessage(token, chatID, "🎌 <b>Топ Аниме Опенингов • MusicMatch</b>\nНажмите на трек, чтобы получить файл:", map[string]interface{}{
		"inline_keyboard": kb,
	})
}

func sendTelegramMessage(token string, chatID int64, text string, replyMarkup interface{}) {
	payload := map[string]interface{}{
		"chat_id": chatID,
		"text":    text,
	}
	if replyMarkup != nil {
		payload["reply_markup"] = replyMarkup
	}
	body, _ := json.Marshal(payload)
	client := &http.Client{Timeout: 10 * time.Second}
	resp, err := client.Post(
		telegramBotURL(token, "sendMessage"),
		"application/json",
		bytes.NewReader(body),
	)
	if err == nil {
		resp.Body.Close()
	}
}

func answerTelegramCallbackQuery(token, callbackID, text string) {
	payload := map[string]interface{}{
		"callback_query_id": callbackID,
	}
	if text != "" {
		payload["text"] = text
	}
	body, _ := json.Marshal(payload)
	client := &http.Client{Timeout: 6 * time.Second}
	resp, err := client.Post(
		telegramBotURL(token, "answerCallbackQuery"),
		"application/json",
		bytes.NewReader(body),
	)
	if err == nil {
		resp.Body.Close()
	}
}

func sendTelegramChatAction(token string, chatID int64, action string) {
	body, _ := json.Marshal(map[string]interface{}{
		"chat_id": chatID,
		"action":  action,
	})
	client := &http.Client{Timeout: 5 * time.Second}
	resp, err := client.Post(
		telegramBotURL(token, "sendChatAction"),
		"application/json",
		bytes.NewReader(body),
	)
	if err == nil {
		resp.Body.Close()
	}
}

func generateRandomTokenHex(byteLen int) string {
	b := make([]byte, byteLen)
	_, _ = rand.Read(b)
	return hex.EncodeToString(b)
}

func formatTelegramAPIError(status int, rawBody string, botUsername string) string {
	low := strings.ToLower(rawBody)
	switch {
	case status == http.StatusForbidden || strings.Contains(low, "bot was blocked") || strings.Contains(low, "user is deactivated"):
		handle := "бота"
		if botUsername != "" {
			handle = "@" + botUsername
		}
		return fmt.Sprintf("Бот заблокирован в Telegram. Откройте %s, разблокируйте и нажмите Start.", handle)
	case status == http.StatusRequestEntityTooLarge || strings.Contains(low, "too big"):
		return "Аудиофайл слишком большой для Telegram (макс. 49 МБ)."
	case status == http.StatusTooManyRequests || strings.Contains(low, "too many requests"):
		return "Слишком частые запросы к Telegram. Подождите пару секунд."
	default:
		if rawBody != "" {
			return fmt.Sprintf("Ошибка Telegram API (%d): %s", status, rawBody)
		}
		return fmt.Sprintf("Ошибка Telegram API (%d)", status)
	}
}

// GET /telegram/status
func TelegramStatusHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	if r.Method != http.MethodGet {
		sendJSONError(w, "Метод не поддерживается", http.StatusMethodNotAllowed)
		return
	}

	userID := extractBearerUserID(r)
	if userID == "" {
		sendJSONError(w, "Требуется авторизация", http.StatusUnauthorized)
		return
	}

	token, botUsername := getTelegramConfig()
	if token == "" {
		json.NewEncoder(w).Encode(map[string]interface{}{
			"enabled":      false,
			"linked":       false,
			"bot_username": "",
			"tg_username":  "",
			"linked_at":    "",
		})
		return
	}

	_, tgUser, linkedAt, linked := db.GetTelegramLinkWithMeta(userID)
	json.NewEncoder(w).Encode(map[string]interface{}{
		"enabled":      true,
		"linked":       linked,
		"bot_username": botUsername,
		"tg_username":  tgUser,
		"linked_at":    linkedAt,
	})
}

// POST /telegram/link (создать одноразовую ссылку) | DELETE /telegram/link (отвязать)
func TelegramLinkHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	userID := extractBearerUserID(r)
	if userID == "" {
		sendJSONError(w, "Требуется авторизация", http.StatusUnauthorized)
		return
	}

	if r.Method == http.MethodDelete {
		_ = db.DeleteTelegramLink(userID)
		json.NewEncoder(w).Encode(map[string]bool{"ok": true})
		return
	}

	if r.Method != http.MethodPost {
		sendJSONError(w, "Метод не поддерживается", http.StatusMethodNotAllowed)
		return
	}

	token, botUsername := getTelegramConfig()
	if token == "" || botUsername == "" {
		sendJSONError(w, "Telegram-бот не настроен на сервере", http.StatusServiceUnavailable)
		return
	}

	linkToken := generateRandomTokenHex(16)
	exp := time.Now().Add(15 * time.Minute).Unix()
	if err := db.CreateTelegramLinkToken(linkToken, userID, exp); err != nil {
		sendJSONError(w, "Не удалось создать ссылку привязки", http.StatusInternalServerError)
		return
	}

	json.NewEncoder(w).Encode(map[string]interface{}{
		"url":             fmt.Sprintf("https://t.me/%s?start=%s", botUsername, linkToken),
		"bot_username":    botUsername,
		"deep_link_token": linkToken,
	})
}

// POST /telegram/test — отправка тестового сообщения в привязанный Telegram
func TelegramTestHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	if r.Method != http.MethodPost {
		sendJSONError(w, "Метод не поддерживается", http.StatusMethodNotAllowed)
		return
	}
	userID := extractBearerUserID(r)
	if userID == "" {
		sendJSONError(w, "Требуется авторизация", http.StatusUnauthorized)
		return
	}
	botToken, _ := getTelegramConfig()
	if botToken == "" {
		sendJSONError(w, "Telegram-бот не настроен на сервере", http.StatusServiceUnavailable)
		return
	}
	chatID, _, linked := db.GetTelegramLink(userID)
	if !linked {
		sendJSONError(w, "Telegram не привязан. Привяжите его в Профиле.", http.StatusBadRequest)
		return
	}

	sendTelegramMessage(botToken, chatID, "🔔 Проверка связи MusicMatch — бот подключён и готов отправлять ваши треки!", buildOpenAppMarkup())
	json.NewEncoder(w).Encode(map[string]interface{}{
		"ok":      true,
		"message": "Тестовое уведомление отправлено",
	})
}

// POST /telegram/send-track — отправляет аудиофайл трека в привязанный Telegram
func TelegramSendTrackHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	if r.Method != http.MethodPost {
		sendJSONError(w, "Метод не поддерживается", http.StatusMethodNotAllowed)
		return
	}

	userID := extractBearerUserID(r)
	if userID == "" {
		sendJSONError(w, "Требуется авторизация", http.StatusUnauthorized)
		return
	}

	botToken, _ := getTelegramConfig()
	if botToken == "" {
		sendJSONError(w, "Telegram-бот не настроен на сервере", http.StatusServiceUnavailable)
		return
	}

	chatID, _, linked := db.GetTelegramLink(userID)
	if !linked {
		sendJSONError(w, "Telegram не привязан. Привяжите его в Профиле.", http.StatusBadRequest)
		return
	}

	var req telegramTrackPayload
	if err := json.NewDecoder(io.LimitReader(r.Body, 16*1024)).Decode(&req); err != nil {
		sendJSONError(w, "Некорректный JSON", http.StatusBadRequest)
		return
	}
	req.VideoID = strings.TrimSpace(req.VideoID)
	if req.VideoID == "" {
		sendJSONError(w, "Не указан video_id", http.StatusBadRequest)
		return
	}

	cached, statusCode, err := deliverTrackToTelegramChat(r.Context(), botToken, chatID, req)
	if err != nil {
		if statusCode < 400 {
			statusCode = http.StatusBadGateway
		}
		sendJSONError(w, err.Error(), statusCode)
		return
	}

	json.NewEncoder(w).Encode(map[string]interface{}{
		"ok":      true,
		"cached":  cached,
		"message": "Трек отправлен в Telegram",
	})
}

// POST /telegram/send-playlist — фоновая отправка до 10 треков плейлиста в Telegram
func TelegramSendPlaylistHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	if r.Method != http.MethodPost {
		sendJSONError(w, "Метод не поддерживается", http.StatusMethodNotAllowed)
		return
	}

	userID := extractBearerUserID(r)
	if userID == "" {
		sendJSONError(w, "Требуется авторизация", http.StatusUnauthorized)
		return
	}

	botToken, _ := getTelegramConfig()
	if botToken == "" {
		sendJSONError(w, "Telegram-бот не настроен на сервере", http.StatusServiceUnavailable)
		return
	}

	chatID, _, linked := db.GetTelegramLink(userID)
	if !linked {
		sendJSONError(w, "Telegram не привязан. Привяжите его в Профиле.", http.StatusBadRequest)
		return
	}

	var req struct {
		Name   string                 `json:"name"`
		Tracks []telegramTrackPayload `json:"tracks"`
	}
	if err := json.NewDecoder(io.LimitReader(r.Body, 128*1024)).Decode(&req); err != nil {
		sendJSONError(w, "Некорректный JSON", http.StatusBadRequest)
		return
	}

	var valid []telegramTrackPayload
	for _, t := range req.Tracks {
		t.VideoID = strings.TrimSpace(t.VideoID)
		if t.VideoID != "" {
			valid = append(valid, t)
		}
		if len(valid) >= 10 {
			break
		}
	}
	if len(valid) == 0 {
		sendJSONError(w, "Плейлист пуст — нечего отправлять", http.StatusBadRequest)
		return
	}

	playlistName := strings.TrimSpace(req.Name)
	if playlistName == "" {
		playlistName = "Плейлист MusicMatch"
	}

	sendTelegramMessage(botToken, chatID, fmt.Sprintf("🎶 Плейлист «%s» (%d трек.): начинаю отправку...", playlistName, len(valid)), nil)

	go func(items []telegramTrackPayload) {
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Minute)
		defer cancel()
		sent := 0
		failed := 0
		for _, item := range items {
			if _, _, err := deliverTrackToTelegramChat(ctx, botToken, chatID, item); err != nil {
				failed++
				log.Printf("[Telegram] Ошибка отправки трека %q (%s) из плейлиста в %d: %v", item.Title, item.VideoID, chatID, err)
			} else {
				sent++
			}
			time.Sleep(500 * time.Millisecond)
		}
		if sent == 0 {
			sendTelegramMessage(botToken, chatID, fmt.Sprintf("⚠️ Не удалось отправить треки из «%s» — источники этих треков временно заблокированы.", playlistName), nil)
		} else if failed > 0 {
			sendTelegramMessage(botToken, chatID, fmt.Sprintf("✅ Отправлено %d из %d треков из «%s».", sent, len(items), playlistName), nil)
		}
	}(valid)

	w.WriteHeader(http.StatusAccepted)
	json.NewEncoder(w).Encode(map[string]interface{}{
		"ok":      true,
		"queued":  len(valid),
		"message": fmt.Sprintf("Отправка %d треков в Telegram запущена", len(valid)),
	})
}

func deliverTrackToTelegramChat(ctx context.Context, botToken string, chatID int64, tr telegramTrackPayload) (bool, int, error) {
	_, botUsername := getTelegramConfig()
	videoID := strings.TrimSpace(tr.VideoID)
	if videoID == "" {
		return false, http.StatusBadRequest, fmt.Errorf("Не указан video_id")
	}

	title := strings.TrimSpace(tr.Title)
	if title == "" {
		title = "Track"
	}
	artist := strings.TrimSpace(tr.Artist)

	caption := fmt.Sprintf("🎵 %s\nОтправлено из MusicMatch", title)
	if artist != "" {
		caption = fmt.Sprintf("🎵 %s — %s\nОтправлено из MusicMatch", artist, title)
	}

	sendTelegramChatAction(botToken, chatID, "upload_audio")

	// 1. Быстрая отправка через сохранённый Telegram file_id (0 секунд скачивания)
	if cachedFileID := db.GetTelegramCachedFileID(videoID); cachedFileID != "" {
		statusCode, rawErr, err := sendTelegramAudioByFileID(botToken, chatID, cachedFileID, title, artist, tr.DurationSeconds, caption)
		if err == nil {
			return true, http.StatusOK, nil
		}
		if statusCode == http.StatusBadRequest {
			// Протухший file_id — сбрасываем кэш и загружаем заново
			db.DeleteTelegramCachedFileID(videoID)
		} else {
			return false, statusCode, fmt.Errorf("%s", formatTelegramAPIError(statusCode, rawErr, botUsername))
		}
	}

	// 2. Получаем/скачиваем аудиопоток (передаём title/artist для точного fallback в SoundCloud)
	audioSource, err := extractAudioURLWithHint(videoID, title, artist)
	if err != nil {
		return false, http.StatusInternalServerError, fmt.Errorf("Не удалось подготовить аудио: %v", err)
	}

	var filePath string
	var tempFile string
	if strings.HasPrefix(audioSource, "local:") {
		filePath = filepath.Join(getAudioCacheDir(), filepath.Base(strings.TrimPrefix(audioSource, "local:")))
	} else {
		dlPath, dlStatus, dlErr := downloadAudioToTempFile(ctx, audioSource)
		if dlErr != nil && (dlStatus == http.StatusForbidden || dlStatus == http.StatusGone) {
			streamCacheMu.Lock()
			delete(streamCache, videoID)
			streamCacheMu.Unlock()
			db.DeleteCachedStreamURL(videoID)
			if refreshed, refErr := extractAudioURLWithHint(videoID, title, artist); refErr == nil && refreshed != "" {
				if strings.HasPrefix(refreshed, "local:") {
					dlPath = filepath.Join(getAudioCacheDir(), filepath.Base(strings.TrimPrefix(refreshed, "local:")))
					dlErr = nil
				} else {
					dlPath, dlStatus, dlErr = downloadAudioToTempFile(ctx, refreshed)
					if dlErr == nil {
						tempFile = dlPath
					}
				}
			}
		} else if dlErr == nil {
			tempFile = dlPath
		}

		// Финальная страховка: если прямая HTTP-ссылка не скачалась, принудительно берём трек через SoundCloud fallback
		if dlErr != nil && !strings.HasPrefix(videoID, "sc_") {
			if scRes, scErr := fallbackYouTubeToSoundCloud(videoID, title, artist); scErr == nil && strings.HasPrefix(scRes, "local:") {
				dlPath = filepath.Join(getAudioCacheDir(), filepath.Base(strings.TrimPrefix(scRes, "local:")))
				dlErr = nil
				tempFile = ""
			}
		}

		if dlErr != nil {
			if tempFile != "" {
				_ = os.Remove(tempFile)
			}
			// Не возвращаем 403/410 источника как 403 клиенту — используем 502 Bad Gateway
			if dlStatus == http.StatusForbidden || dlStatus == http.StatusGone {
				dlStatus = http.StatusBadGateway
			}
			return false, dlStatus, dlErr
		}
		filePath = dlPath
		if tempFile != "" {
			defer os.Remove(tempFile)
		}
	}

	filename := sanitizeDownloadFilename(strings.TrimSpace(artist + " - " + title))
	if filename == "file" || filename == "-" {
		filename = videoID
	}
	if !strings.HasSuffix(strings.ToLower(filename), ".m4a") {
		filename += ".m4a"
	}

	thumbBytes := prepareTelegramThumbnail(ctx, tr.ThumbnailURL)

	fileID, statusCode, rawErr, sendErr := sendTelegramAudioFile(botToken, chatID, filePath, filename, title, artist, tr.DurationSeconds, caption, thumbBytes)
	if sendErr != nil {
		if statusCode > 0 {
			return false, statusCode, fmt.Errorf("%s", formatTelegramAPIError(statusCode, rawErr, botUsername))
		}
		return false, http.StatusBadGateway, fmt.Errorf("Ошибка отправки в Telegram: %v", sendErr)
	}
	if fileID != "" {
		db.SaveTelegramCachedFileID(videoID, fileID)
	}
	return false, http.StatusOK, nil
}

func downloadAudioToTempFile(ctx context.Context, audioURL string) (string, int, error) {
	tmp, err := os.CreateTemp("", "mm_tg_*.m4a")
	if err != nil {
		return "", http.StatusInternalServerError, fmt.Errorf("Ошибка создания временного файла")
	}
	tempPath := tmp.Name()

	dlReq, err := http.NewRequestWithContext(ctx, http.MethodGet, audioURL, nil)
	if err != nil {
		tmp.Close()
		_ = os.Remove(tempPath)
		return "", http.StatusInternalServerError, fmt.Errorf("Ошибка запроса аудио")
	}
	dlReq.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36")

	dlResp, err := audioProxyClient.Do(dlReq)
	if err != nil {
		tmp.Close()
		_ = os.Remove(tempPath)
		return "", http.StatusBadGateway, fmt.Errorf("Не удалось скачать аудиопоток для Telegram")
	}
	defer dlResp.Body.Close()

	if dlResp.StatusCode >= 400 {
		tmp.Close()
		_ = os.Remove(tempPath)
		return "", dlResp.StatusCode, fmt.Errorf("Источник аудио вернул ошибку (%d)", dlResp.StatusCode)
	}

	n, copyErr := io.Copy(tmp, io.LimitReader(dlResp.Body, maxTelegramAudioBytes+1))
	tmp.Close()
	if copyErr != nil || n == 0 || n > maxTelegramAudioBytes {
		_ = os.Remove(tempPath)
		return "", http.StatusRequestEntityTooLarge, fmt.Errorf("Файл слишком большой для отправки в Telegram (>49 МБ)")
	}
	return tempPath, http.StatusOK, nil
}

func prepareTelegramThumbnail(ctx context.Context, thumbURL string) []byte {
	u := strings.TrimSpace(thumbURL)
	if !strings.HasPrefix(u, "https://") && !strings.HasPrefix(u, "http://") {
		return nil
	}

	tCtx, cancel := context.WithTimeout(ctx, 4*time.Second)
	defer cancel()

	req, err := http.NewRequestWithContext(tCtx, http.MethodGet, u, nil)
	if err != nil {
		return nil
	}
	resp, err := (&http.Client{Timeout: 4 * time.Second}).Do(req)
	if err != nil {
		return nil
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil
	}

	raw, err := io.ReadAll(io.LimitReader(resp.Body, maxTelegramThumbInputByte))
	if err != nil || len(raw) == 0 {
		return nil
	}

	// Конвертируем в JPEG ≤320x320 через ffmpeg (требование Telegram sendAudio thumbnail)
	ffCtx, ffCancel := context.WithTimeout(ctx, 4*time.Second)
	defer ffCancel()
	cmd := exec.CommandContext(ffCtx, "ffmpeg",
		"-y", "-v", "error",
		"-i", "pipe:0",
		"-vf", "scale='min(320,iw)':'min(320,ih)':force_original_aspect_ratio=decrease",
		"-q:v", "5",
		"-f", "image2", "-vcodec", "mjpeg",
		"pipe:1",
	)
	cmd.Stdin = bytes.NewReader(raw)
	var out bytes.Buffer
	cmd.Stdout = &out
	if err := cmd.Run(); err == nil && out.Len() > 0 && out.Len() <= maxTelegramThumbBytes {
		return out.Bytes()
	}

	// Если исходник уже JPEG и меньше 200 КБ — используем напрямую
	if len(raw) <= maxTelegramThumbBytes && len(raw) >= 2 && raw[0] == 0xFF && raw[1] == 0xD8 {
		return raw
	}
	return nil
}

func sendTelegramAudioByFileID(botToken string, chatID int64, fileID, title, artist string, durationSec int, caption string) (int, string, error) {
	payload := map[string]interface{}{
		"chat_id":      chatID,
		"audio":        fileID,
		"title":        title,
		"caption":      caption,
		"reply_markup": buildOpenAppMarkup(),
	}
	if artist != "" {
		payload["performer"] = artist
	}
	if durationSec > 0 {
		payload["duration"] = durationSec
	}

	body, _ := json.Marshal(payload)
	req, err := http.NewRequest(
		http.MethodPost,
		telegramBotURL(botToken, "sendAudio"),
		bytes.NewReader(body),
	)
	if err != nil {
		return 0, "", err
	}
	req.Header.Set("Content-Type", "application/json")

	resp, err := (&http.Client{Timeout: 20 * time.Second}).Do(req)
	if err != nil {
		return 0, "", err
	}
	defer resp.Body.Close()

	if resp.StatusCode >= 400 {
		errBody, _ := io.ReadAll(io.LimitReader(resp.Body, 1024))
		return resp.StatusCode, string(errBody), fmt.Errorf("status %d", resp.StatusCode)
	}
	return resp.StatusCode, "", nil
}

func sendTelegramAudioFile(
	botToken string,
	chatID int64,
	filePath, filename, title, artist string,
	durationSec int,
	caption string,
	thumbBytes []byte,
) (string, int, string, error) {
	f, err := os.Open(filePath)
	if err != nil {
		return "", 0, "", err
	}
	defer f.Close()

	var body bytes.Buffer
	writer := multipart.NewWriter(&body)

	_ = writer.WriteField("chat_id", fmt.Sprintf("%d", chatID))
	_ = writer.WriteField("title", title)
	if artist != "" {
		_ = writer.WriteField("performer", artist)
	}
	if durationSec > 0 {
		_ = writer.WriteField("duration", strconv.Itoa(durationSec))
	}
	_ = writer.WriteField("caption", caption)
	if markupBytes, err := json.Marshal(buildOpenAppMarkup()); err == nil {
		_ = writer.WriteField("reply_markup", string(markupBytes))
	}

	if len(thumbBytes) > 0 {
		if tPart, err := writer.CreateFormFile("thumbnail", "cover.jpg"); err == nil {
			_, _ = tPart.Write(thumbBytes)
		}
	}

	part, err := writer.CreateFormFile("audio", filename)
	if err != nil {
		return "", 0, "", err
	}
	if _, err := io.Copy(part, f); err != nil {
		return "", 0, "", err
	}
	if err := writer.Close(); err != nil {
		return "", 0, "", err
	}

	req, err := http.NewRequest(
		http.MethodPost,
		telegramBotURL(botToken, "sendAudio"),
		&body,
	)
	if err != nil {
		return "", 0, "", err
	}
	req.Header.Set("Content-Type", writer.FormDataContentType())

	client := &http.Client{Timeout: 60 * time.Second}
	resp, err := client.Do(req)
	if err != nil {
		return "", 0, "", err
	}
	defer resp.Body.Close()

	respBytes, _ := io.ReadAll(io.LimitReader(resp.Body, 8192))
	if resp.StatusCode >= 400 {
		return "", resp.StatusCode, string(respBytes), fmt.Errorf("status %d", resp.StatusCode)
	}

	var tgResp struct {
		OK     bool `json:"ok"`
		Result struct {
			Audio struct {
				FileID string `json:"file_id"`
			} `json:"audio"`
		} `json:"result"`
	}
	if err := json.Unmarshal(respBytes, &tgResp); err == nil && tgResp.OK {
		return tgResp.Result.Audio.FileID, resp.StatusCode, "", nil
	}
	return "", resp.StatusCode, "", nil
}
