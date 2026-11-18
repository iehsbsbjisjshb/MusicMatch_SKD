package handlers

import (
	"database/sql"
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"strings"
	"sync"
	"time"

	"musicmatch-backend/db"
	"musicmatch-backend/models"

	"github.com/gorilla/websocket"
)

var upgrader = websocket.Upgrader{
	CheckOrigin: func(r *http.Request) bool {
		origin := r.Header.Get("Origin")
		if origin == "" {
			return true // Разрешаем non-browser клиентам (мобильные, десктоп, CLI)
		}
		return IsOriginAllowed(origin)
	},
	ReadBufferSize:  4096,
	WriteBufferSize: 4096,
}

// Client представляет активное подключение пользователя
type Client struct {
	UserID   string
	Conn     *websocket.Conn
	Send     chan []byte
	isClosed bool
	mu       sync.Mutex
}

// SafeSend отправляет сообщение в канал Send, предотвращая panic: send on closed channel и зависания
func (c *Client) SafeSend(data []byte) bool {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.isClosed {
		return false
	}
	select {
	case c.Send <- data:
		return true
	default:
		return false
	}
}

// Close безопасно закрывает канал и сетевое соединение клиента
func (c *Client) Close() {
	c.mu.Lock()
	defer c.mu.Unlock()
	if !c.isClosed {
		c.isClosed = true
		close(c.Send)
		if c.Conn != nil {
			c.Conn.Close()
		}
	}
}

// Hub управляет всеми подключениями и ретрансляцией
type Hub struct {
	sync.RWMutex
	clients map[string]*Client
	pending map[string][]models.WSMessage // Временная очередь в памяти (макс. 50 на пользователя)
}

var ChatHub = &Hub{
	clients: make(map[string]*Client),
	pending: make(map[string][]models.WSMessage),
}

// Подключение пользователя: закрывает предыдущую сессию пользователя при реконнекте
func (h *Hub) Register(client *Client) {
	h.Lock()
	if existing, ok := h.clients[client.UserID]; ok {
		existing.Close()
	}
	h.clients[client.UserID] = client
	pendingMsgs := h.pending[client.UserID]
	delete(h.pending, client.UserID)
	h.Unlock()

	log.Printf("[Chat] Пользователь подключен: %s (всего онлайн: %d)", client.UserID, len(h.clients))

	// Доставляем ожидающие сообщения из памяти
	if len(pendingMsgs) > 0 {
		for _, msg := range pendingMsgs {
			data, err := json.Marshal(msg)
			if err == nil {
				client.SafeSend(data)
			}
		}
	}

	// Доставляем ожидающие сообщения из SQLite базы данных
	if db.DB != nil {
		rows, err := db.DB.Query(
			"SELECT id, sender_id, recipient_id, payload, timestamp FROM messages WHERE recipient_id = ? AND is_delivered = 0 ORDER BY timestamp ASC",
			client.UserID,
		)
		if err == nil {
			var deliveredIDs []string
			for rows.Next() {
				var msg models.WSMessage
				msg.Type = "message"
				if err := rows.Scan(&msg.ID, &msg.From, &msg.To, &msg.Payload, &msg.Timestamp); err == nil {
					data, _ := json.Marshal(msg)
					if client.SafeSend(data) {
						deliveredIDs = append(deliveredIDs, msg.ID)
					}
				}
			}
			rows.Close()
			for _, id := range deliveredIDs {
				db.DB.Exec("UPDATE messages SET is_delivered = 1 WHERE id = ?", id)
			}
		}
	}
}

// Отключение пользователя: проверяет указатель клиента во избежание race condition при быстром реконнекте
func (h *Hub) Unregister(client *Client) {
	if client == nil {
		return
	}
	h.Lock()
	defer h.Unlock()
	if current, ok := h.clients[client.UserID]; ok && current == client {
		delete(h.clients, client.UserID)
		client.Close()
		log.Printf("[Chat] Пользователь отключен: %s (всего онлайн: %d)", client.UserID, len(h.clients))
	}
}

// UnregisterUser отключает пользователя по UserID
func (h *Hub) UnregisterUser(userID string) {
	h.Lock()
	defer h.Unlock()
	if client, ok := h.clients[userID]; ok {
		delete(h.clients, userID)
		client.Close()
		log.Printf("[Chat] Пользователь отключен по ID: %s (всего онлайн: %d)", userID, len(h.clients))
	}
}

// Отправка сообщения получателю
func (h *Hub) SendToUser(msg models.WSMessage) {
	h.RLock()
	recipient, online := h.clients[msg.To]
	h.RUnlock()

	data, err := json.Marshal(msg)
	if err != nil {
		return
	}

	deliveredInt := 0
	if online {
		if recipient.SafeSend(data) {
			deliveredInt = 1
		} else {
			h.Unregister(recipient)
			deliveredInt = 0
		}
	}

	// Сохраняем в постоянную базу данных SQLite (ON CONFLICT(id) DO NOTHING предотвращает подделку и перезапись истории)
	if db.DB != nil && msg.Type == "message" && msg.ID != "" {
		if msg.Timestamp == "" {
			msg.Timestamp = time.Now().UTC().Format(time.RFC3339)
		}
		db.DB.Exec(
			"INSERT INTO messages (id, sender_id, recipient_id, payload, timestamp, is_delivered) VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT(id) DO NOTHING",
			msg.ID, msg.From, msg.To, msg.Payload, msg.Timestamp, deliveredInt,
		)
	}

	if !online {
		// Сохраняем также ВРЕМЕННО в памяти (максимум 50 сообщений на пользователя; без создания спящих 24h горутин)
		h.Lock()
		if len(h.pending[msg.To]) < 50 {
			h.pending[msg.To] = append(h.pending[msg.To], msg)
		}
		h.Unlock()
	}
}

// Проверка онлайн-статуса
func (h *Hub) IsOnline(userID string) bool {
	h.RLock()
	defer h.RUnlock()
	_, ok := h.clients[userID]
	return ok
}

// Broadcast отправляет сообщение всем активным клиентам
func (h *Hub) Broadcast(msg models.WSMessage) {
	data, err := json.Marshal(msg)
	if err != nil {
		return
	}
	h.RLock()
	defer h.RUnlock()
	for _, client := range h.clients {
		client.SafeSend(data)
	}
}

type UserChatInfo struct {
	ID          string `json:"id"`
	Username    string `json:"username"`
	DisplayName string `json:"display_name,omitempty"`
	AvatarURL   string `json:"avatar_url,omitempty"`
	Bio         string `json:"bio,omitempty"`
	IsOnline    bool   `json:"is_online"`
}

// GET /chat/users?q={search_query}
func ChatUsersHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")

	// Проверяем токен авторизации (Authorization: Bearer <token>)
	authHeader := r.Header.Get("Authorization")
	var tokenStr string
	if strings.HasPrefix(authHeader, "Bearer ") {
		tokenStr = strings.TrimPrefix(authHeader, "Bearer ")
	} else {
		tokenStr = r.URL.Query().Get("token")
	}

	if tokenStr == "" {
		sendJSONError(w, "Требуется авторизация для доступа к контактам", http.StatusUnauthorized)
		return
	}

	claims, err := VerifyToken(tokenStr)
	if err != nil {
		sendJSONError(w, "Невалидный токен", http.StatusUnauthorized)
		return
	}

	callerID, ok := claims["sub"].(string)
	if !ok || callerID == "" {
		sendJSONError(w, "Неверный идентификатор пользователя в токене", http.StatusUnauthorized)
		return
	}

	q := strings.TrimSpace(strings.TrimPrefix(r.URL.Query().Get("q"), "@"))

	var rows *sql.Rows

	if q != "" {
		if len(q) < 2 {
			sendJSONError(w, "Поисковый запрос должен содержать минимум 2 символа", http.StatusBadRequest)
			return
		}
		// Экранируем специальные символы LIKE (% и _) для защиты от wildcard-инъекций
		escapedQ := strings.ReplaceAll(q, `\`, `\\`)
		escapedQ = strings.ReplaceAll(escapedQ, `%`, `\%`)
		escapedQ = strings.ReplaceAll(escapedQ, `_`, `\_`)
		pattern := "%" + escapedQ + "%"

		// Ищем по юзернейму или отображаемому имени, НИКОГДА по email (защита от утечки PII)
		rows, err = db.DB.Query(
			"SELECT id, username, COALESCE(display_name, ''), COALESCE(avatar_url, ''), COALESCE(bio, '') FROM users WHERE id != ? AND (LOWER(username) LIKE LOWER(?) ESCAPE '\\' OR LOWER(display_name) LIKE LOWER(?) ESCAPE '\\') ORDER BY username ASC LIMIT 20",
			callerID, pattern, pattern,
		)
	} else {
		// Возвращаем пользователей, с которыми есть диалог или другие зарегистрированные пользователи для общения
		rows, err = db.DB.Query(`
			SELECT id, username, COALESCE(display_name, ''), COALESCE(avatar_url, ''), COALESCE(bio, '') FROM users
			WHERE id != ?
			ORDER BY (
				CASE WHEN id IN (
					SELECT sender_id FROM messages WHERE recipient_id = ?
					UNION
					SELECT recipient_id FROM messages WHERE sender_id = ?
				) THEN 0 ELSE 1 END
			), username ASC LIMIT 50
		`, callerID, callerID, callerID)
	}

	if err != nil {
		log.Printf("[Chat] Ошибка получения пользователей: %v", err)
		sendJSONError(w, "Внутренняя ошибка сервера", http.StatusInternalServerError)
		return
	}
	defer rows.Close()

	users := make([]UserChatInfo, 0)
	for rows.Next() {
		var u UserChatInfo
		if err := rows.Scan(&u.ID, &u.Username, &u.DisplayName, &u.AvatarURL, &u.Bio); err == nil {
			if u.DisplayName == "" {
				u.DisplayName = u.Username
			}
			u.IsOnline = ChatHub.IsOnline(u.ID)
			users = append(users, u)
		}
	}

	json.NewEncoder(w).Encode(users)
}

// GET /chat/status?user_id={id}
func ChatStatusHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")

	authHeader := r.Header.Get("Authorization")
	var tokenStr string
	if strings.HasPrefix(authHeader, "Bearer ") {
		tokenStr = strings.TrimPrefix(authHeader, "Bearer ")
	} else {
		tokenStr = r.URL.Query().Get("token")
	}

	if tokenStr == "" {
		sendJSONError(w, "Требуется авторизация (отсутствует токен)", http.StatusUnauthorized)
		return
	}

	if _, err := VerifyToken(tokenStr); err != nil {
		sendJSONError(w, "Невалидный токен", http.StatusUnauthorized)
		return
	}

	userID := r.URL.Query().Get("user_id")
	if userID == "" {
		sendJSONError(w, "Параметр user_id обязателен", http.StatusBadRequest)
		return
	}

	isOnline := ChatHub.IsOnline(userID)
	json.NewEncoder(w).Encode(map[string]interface{}{
		"user_id":   userID,
		"is_online": isOnline,
	})
}

type SyncMessageItem struct {
	ID        string `json:"id"`
	SenderID  string `json:"sender_id"`
	ToID      string `json:"to_id"`
	Payload   string `json:"payload"`
	Timestamp string `json:"timestamp"`
	Status    string `json:"status"`
}

// GET /chat/sync?me={user_id}&since={timestamp}
func ChatSyncHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")

	authHeader := r.Header.Get("Authorization")
	var tokenStr string
	if strings.HasPrefix(authHeader, "Bearer ") {
		tokenStr = strings.TrimPrefix(authHeader, "Bearer ")
	} else {
		tokenStr = r.URL.Query().Get("token")
	}

	if tokenStr == "" {
		sendJSONError(w, "Требуется авторизация (отсутствует токен)", http.StatusUnauthorized)
		return
	}

	claims, err := VerifyToken(tokenStr)
	if err != nil {
		sendJSONError(w, "Невалидный токен", http.StatusUnauthorized)
		return
	}

	callerID, ok := claims["sub"].(string)
	if !ok || callerID == "" {
		sendJSONError(w, "Неверный идентификатор пользователя в токене", http.StatusUnauthorized)
		return
	}

	// Защита от IDOR: если указан ?me=, он обязан совпадать с callerID из JWT токена
	me := r.URL.Query().Get("me")
	if me != "" && me != callerID {
		sendJSONError(w, "Доступ запрещен: идентификатор пользователя не совпадает с токеном", http.StatusForbidden)
		return
	}
	me = callerID

	since := r.URL.Query().Get("since")
	var rows *sql.Rows

	if since != "" {
		rows, err = db.DB.Query(
			"SELECT id, sender_id, recipient_id, payload, timestamp, is_delivered FROM messages WHERE (sender_id = ? OR recipient_id = ?) AND timestamp > ? ORDER BY timestamp ASC LIMIT 300",
			me, me, since,
		)
	} else {
		rows, err = db.DB.Query(
			"SELECT id, sender_id, recipient_id, payload, timestamp, is_delivered FROM messages WHERE (sender_id = ? OR recipient_id = ?) ORDER BY timestamp ASC LIMIT 300",
			me, me,
		)
	}

	if err != nil {
		log.Printf("[Chat] Ошибка синхронизации сообщений: %v", err)
		sendJSONError(w, "Внутренняя ошибка сервера", http.StatusInternalServerError)
		return
	}
	defer rows.Close()

	list := make([]SyncMessageItem, 0)
	for rows.Next() {
		var item SyncMessageItem
		var delivered int
		if err := rows.Scan(&item.ID, &item.SenderID, &item.ToID, &item.Payload, &item.Timestamp, &delivered); err == nil {
			if delivered == 1 {
				item.Status = "delivered"
			} else {
				item.Status = "sent"
			}
			list = append(list, item)
		}
	}

	json.NewEncoder(w).Encode(list)
}

func getBotReply(input string) string {
	lower := strings.ToLower(input)
	if strings.Contains(lower, "привет") || strings.Contains(lower, "здравствуй") || strings.Contains(lower, "хай") || strings.Contains(lower, "hello") || strings.Contains(lower, "hey") {
		return "Привет! Рад тебя слышать в MusicMatch 🎵 Твой чат работает на ультрабыстром Go WebSocket сервере! Как твоё настроение?"
	}
	if strings.Contains(lower, "дела") || strings.Contains(lower, "как ты") {
		return "Отлично! Слушаю треки и мгновенно пересылаю сообщения ⚡ А что сейчас играет у тебя?"
	}
	if strings.Contains(lower, "музык") || strings.Contains(lower, "песн") || strings.Contains(lower, "трек") || strings.Contains(lower, "посоветуй") {
		return "Попробуй заглянуть во вкладку «Поиск»! Мы как раз обновили поиск — теперь там исключительно студийные релизы из YouTube Music без лишних роликов 🎧"
	}
	if strings.Contains(lower, "рок") || strings.Contains(lower, "metal") || strings.Contains(lower, "queen") {
		return "Рок — это вечная классика! 🎸 Попробуй найти треки Queen во вкладке «Поиск»!"
	}
	if strings.Contains(lower, "рэп") || strings.Contains(lower, "хип") || strings.Contains(lower, "rap") {
		return "Отличный выбор битов! 🎤 В разделе «Знакомства» можно найти единомышленников по рэпу."
	}
	if strings.Contains(lower, "поп") || strings.Contains(lower, "pop") {
		return "Поп-хиты всегда поднимают настроение ✨ Загляни в блок настроения на главной странице!"
	}
	return "Сообщение доставлено мгновенно через Go WebSocket relay! ⚡ Можешь открыть второе окно браузера (Инкогнито), зарегистрировать второй аккаунт и переписываться в реальном времени между пользователями!"
}

// sanitizeServerPayload удаляет непечатные управляющие символы и нулевые байты
func sanitizeServerPayload(s string) string {
	var sb strings.Builder
	for _, r := range s {
		if r == '\n' || r == '\r' || r == '\t' {
			sb.WriteRune(r)
			continue
		}
		if (r >= 0 && r < 32) || (r >= 127 && r < 160) {
			continue
		}
		sb.WriteRune(r)
	}
	return strings.TrimSpace(sb.String())
}

// wsMessageLimiter реализует Token Bucket ограничение для каждого отдельного WebSocket соединения
type wsMessageLimiter struct {
	tokens     float64
	capacity   float64
	rate       float64
	lastUpdate time.Time
}

func newWSMessageLimiter(rate, capacity float64) *wsMessageLimiter {
	return &wsMessageLimiter{
		tokens:     capacity,
		capacity:   capacity,
		rate:       rate,
		lastUpdate: time.Now(),
	}
}

func (l *wsMessageLimiter) Allow() bool {
	now := time.Now()
	elapsed := now.Sub(l.lastUpdate).Seconds()
	l.tokens += elapsed * l.rate
	if l.tokens > l.capacity {
		l.tokens = l.capacity
	}
	l.lastUpdate = now
	if l.tokens >= 1.0 {
		l.tokens -= 1.0
		return true
	}
	return false
}

// WebSocket обработчик: поддерживает безопасный вход через JSON auth payload (без токена в URL!)
func WebSocketHandler(w http.ResponseWriter, r *http.Request) {
	conn, err := upgrader.Upgrade(w, r, nil)
	if err != nil {
		log.Printf("[Chat] Ошибка апгрейда WS: %v", err)
		return
	}

	var userID string

	// 1. Проверяем токен из query параметра ?token=... (для обратной совместимости)
	tokenStr := r.URL.Query().Get("token")
	if tokenStr != "" {
		if claims, err := VerifyToken(tokenStr); err == nil {
			if sub, ok := claims["sub"].(string); ok {
				userID = sub
			}
		}
	}

	// 2. Если токена нет в URL (безопасный режим без утечек в логах), требуем handshake сообщение
	conn.SetReadLimit(65536)
	if userID == "" {
		conn.SetReadDeadline(time.Now().Add(5 * time.Second))
		_, raw, err := conn.ReadMessage()
		if err != nil {
			conn.WriteJSON(map[string]string{"type": "auth_error", "message": "Таймаут ожидания авторизации"})
			conn.Close()
			return
		}
		var authMsg struct {
			Type  string `json:"type"`
			Token string `json:"token"`
		}
		if err := json.Unmarshal(raw, &authMsg); err != nil || authMsg.Type != "auth" || authMsg.Token == "" {
			conn.WriteJSON(map[string]string{"type": "auth_error", "message": "Требуется авторизация"})
			conn.Close()
			return
		}
		claims, err := VerifyToken(authMsg.Token)
		if err != nil {
			conn.WriteJSON(map[string]string{"type": "auth_error", "message": "Невалидный токен"})
			conn.Close()
			return
		}
		sub, ok := claims["sub"].(string)
		if !ok || sub == "" {
			conn.WriteJSON(map[string]string{"type": "auth_error", "message": "Неверный идентификатор пользователя"})
			conn.Close()
			return
		}
		userID = sub
		// Подтверждаем клиенту успешную авторизацию
		conn.WriteJSON(map[string]string{"type": "auth_ok", "user_id": userID})
	}

	client := &Client{
		UserID: userID,
		Conn:   conn,
		Send:   make(chan []byte, 256),
	}

	ChatHub.Register(client)

	// Ограничитель частоты сообщений: 15 сообщений/сек с всплеском до 30
	msgLimiter := newWSMessageLimiter(15.0, 30.0)

	// Горутина записи сообщений в сокет
	go func() {
		defer func() {
			client.Close()
		}()
		for message := range client.Send {
			conn.SetWriteDeadline(time.Now().Add(10 * time.Second))
			if err := conn.WriteMessage(websocket.TextMessage, message); err != nil {
				return
			}
		}
	}()

	// Цикл чтения сообщений от клиента
	defer func() {
		ChatHub.Unregister(client)
		client.Close()
	}()

	conn.SetReadLimit(65536)
	conn.SetReadDeadline(time.Now().Add(60 * time.Second))
	conn.SetPongHandler(func(string) error {
		conn.SetReadDeadline(time.Now().Add(60 * time.Second))
		return nil
	})

	for {
		_, raw, err := conn.ReadMessage()
		if err != nil {
			break
		}
		conn.SetReadDeadline(time.Now().Add(60 * time.Second))

		var msg models.WSMessage
		if err := json.Unmarshal(raw, &msg); err != nil {
			continue
		}

		// Проверка частоты сообщений от данного соединения
		if !msgLimiter.Allow() {
			client.SafeSend([]byte(`{"type":"error","message":"Слишком много сообщений. Пожалуйста, подождите."}`))
			continue
		}

		switch msg.Type {
		case "message":
			if msg.To == "" || msg.Payload == "" || msg.ID == "" {
				continue
			}

			// Серверное ограничение длины сообщения (макс. 4000 символов)
			if len(msg.Payload) > 4000 {
				client.SafeSend([]byte(`{"type":"error","message":"Длина сообщения превышает лимит (макс. 4000 символов)"}`))
				continue
			}

			cleanedPayload := sanitizeServerPayload(msg.Payload)
			if cleanedPayload == "" {
				continue
			}
			msg.Payload = cleanedPayload

			timestamp := time.Now().UTC().Format(time.RFC3339)
			isDelivered := ChatHub.IsOnline(msg.To)

			// Ретранслируем получателю
			outgoing := models.WSMessage{
				Type:      "message",
				ID:        msg.ID,
				From:      userID,
				To:        msg.To,
				Payload:   msg.Payload,
				Timestamp: timestamp,
			}
			ChatHub.SendToUser(outgoing)

			// Подтверждение (ACK) отправителю
			status := "pending"
			if isDelivered || msg.To == "bot" {
				status = "delivered"
			}
			ack := models.WSMessage{
				Type:   "ack",
				ID:     msg.ID,
				Status: status,
			}
			ackData, _ := json.Marshal(ack)
			client.SafeSend(ackData)

			// Если сообщение боту — автоответ с задержкой
			if msg.To == "bot" {
				go func(senderID, text string) {
					time.Sleep(350 * time.Millisecond)
					reply := getBotReply(text)
					botMsg := models.WSMessage{
						Type:      "message",
						ID:        fmt.Sprintf("bot_%d", time.Now().UnixNano()),
						From:      "bot",
						To:        senderID,
						Payload:   reply,
						Timestamp: time.Now().UTC().Format(time.RFC3339),
					}
					ChatHub.SendToUser(botMsg)
				}(userID, msg.Payload)
			}

		case "typing":
			if msg.To != "" {
				ChatHub.SendToUser(models.WSMessage{
					Type:     "typing",
					From:     userID,
					To:       msg.To,
					IsTyping: msg.IsTyping,
				})
			}

		case "ping":
			pongData, _ := json.Marshal(models.WSMessage{Type: "pong"})
			client.SafeSend(pongData)
		}
	}
}
