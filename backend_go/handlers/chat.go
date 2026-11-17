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
		return true // Разрешаем CORS для WebSocket
	},
	ReadBufferSize:  4096,
	WriteBufferSize: 4096,
}

// Client представляет активное подключение пользователя
type Client struct {
	UserID string
	Conn   *websocket.Conn
	Send   chan []byte
}

// Hub управляет всеми подключениями и ретрансляцией
type Hub struct {
	sync.RWMutex
	clients map[string]*Client
	pending map[string][]models.WSMessage // Временная очередь в памяти (макс. 24 часа)
}

var ChatHub = &Hub{
	clients: make(map[string]*Client),
	pending: make(map[string][]models.WSMessage),
}

// Подключение пользователя
func (h *Hub) Register(client *Client) {
	h.Lock()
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
				select {
				case client.Send <- data:
				default:
				}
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
					select {
					case client.Send <- data:
						deliveredIDs = append(deliveredIDs, msg.ID)
					default:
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

// Отключение пользователя
func (h *Hub) Unregister(userID string) {
	h.Lock()
	if client, ok := h.clients[userID]; ok {
		close(client.Send)
		delete(h.clients, userID)
		log.Printf("[Chat] Пользователь отключен: %s (всего онлайн: %d)", userID, len(h.clients))
	}
	h.Unlock()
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
		deliveredInt = 1
		select {
		case recipient.Send <- data:
		default:
			h.Unregister(msg.To)
			deliveredInt = 0
		}
	}

	// Сохраняем в постоянную базу данных SQLite
	if db.DB != nil && msg.Type == "message" && msg.ID != "" {
		if msg.Timestamp == "" {
			msg.Timestamp = time.Now().UTC().Format(time.RFC3339)
		}
		db.DB.Exec(
			"INSERT OR REPLACE INTO messages (id, sender_id, recipient_id, payload, timestamp, is_delivered) VALUES (?, ?, ?, ?, ?, ?)",
			msg.ID, msg.From, msg.To, msg.Payload, msg.Timestamp, deliveredInt,
		)
	}

	if !online {
		// Сохраняем также ВРЕМЕННО в памяти
		h.Lock()
		h.pending[msg.To] = append(h.pending[msg.To], msg)
		h.Unlock()

		// Авто-удаление через 24 часа
		go func(recipientID, msgID string) {
			time.Sleep(24 * time.Hour)
			h.Lock()
			msgs := h.pending[recipientID]
			filtered := make([]models.WSMessage, 0, len(msgs))
			for _, m := range msgs {
				if m.ID != msgID {
					filtered = append(filtered, m)
				}
			}
			h.pending[recipientID] = filtered
			h.Unlock()
		}(msg.To, msg.ID)
	}
}

// Проверка онлайн-статуса
func (h *Hub) IsOnline(userID string) bool {
	h.RLock()
	defer h.RUnlock()
	_, ok := h.clients[userID]
	return ok
}

type UserChatInfo struct {
	ID       string `json:"id"`
	Username string `json:"username"`
	IsOnline bool   `json:"is_online"`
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

	var callerID string
	if tokenStr != "" {
		if claims, err := VerifyToken(tokenStr); err == nil {
			if sub, ok := claims["sub"].(string); ok {
				callerID = sub
			}
		}
	}

	// Фолбэк на параметр me (для обратной совместимости)
	if callerID == "" {
		callerID = r.URL.Query().Get("me")
	}

	if callerID == "" {
		sendJSONError(w, "Требуется авторизация для доступа к контактам", http.StatusUnauthorized)
		return
	}

	q := strings.TrimSpace(strings.TrimPrefix(r.URL.Query().Get("q"), "@"))

	var rows *sql.Rows
	var err error

	if q != "" {
		if len(q) < 2 {
			sendJSONError(w, "Поисковый запрос должен содержать минимум 2 символа", http.StatusBadRequest)
			return
		}
		pattern := "%" + q + "%"
		// Ищем ТОЛЬКО по юзернейму, НИКОГДА по email (защита от утечки PII)
		rows, err = db.DB.Query(
			"SELECT id, username FROM users WHERE id != ? AND LOWER(username) LIKE LOWER(?) ORDER BY username ASC LIMIT 20",
			callerID, pattern,
		)
	} else {
		// Возвращаем только пользователей, с которыми есть история сообщений
		rows, err = db.DB.Query(`
			SELECT DISTINCT u.id, u.username FROM users u
			WHERE u.id IN (
				SELECT sender_id FROM messages WHERE recipient_id = ?
				UNION
				SELECT recipient_id FROM messages WHERE sender_id = ?
			) AND u.id != ?
			ORDER BY u.username ASC LIMIT 50
		`, callerID, callerID, callerID)
	}

	if err != nil {
		sendJSONError(w, "Ошибка получения пользователей: "+err.Error(), http.StatusInternalServerError)
		return
	}
	defer rows.Close()

	users := make([]UserChatInfo, 0)
	for rows.Next() {
		var u UserChatInfo
		if err := rows.Scan(&u.ID, &u.Username); err == nil {
			u.IsOnline = ChatHub.IsOnline(u.ID)
			users = append(users, u)
		}
	}

	json.NewEncoder(w).Encode(users)
}

// GET /chat/status?user_id={id}
func ChatStatusHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	userID := r.URL.Query().Get("user_id")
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
	me := r.URL.Query().Get("me")
	if me == "" {
		sendJSONError(w, "Параметр me обязателен", http.StatusBadRequest)
		return
	}

	since := r.URL.Query().Get("since")
	var rows *sql.Rows
	var err error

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
		sendJSONError(w, "Ошибка синхронизации сообщений: "+err.Error(), http.StatusInternalServerError)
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

	// Горутина записи сообщений в сокет
	go func() {
		defer func() {
			conn.Close()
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
		ChatHub.Unregister(userID)
		conn.Close()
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

		switch msg.Type {
		case "message":
			if msg.To == "" || msg.Payload == "" || msg.ID == "" {
				continue
			}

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
			client.Send <- ackData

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
			client.Send <- pongData
		}
	}
}
