package handlers

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"musicmatch-backend/db"

	"github.com/golang-jwt/jwt/v5"
)

func makeTestJWT(t *testing.T, userID string) string {
	t.Helper()
	token := jwt.NewWithClaims(jwt.SigningMethodHS256, jwt.MapClaims{
		"sub": userID,
		"exp": time.Now().Add(time.Hour).Unix(),
	})
	signed, err := token.SignedString(jwtSecret)
	if err != nil {
		t.Fatalf("failed to sign JWT: %v", err)
	}
	return signed
}

func syncMessagesForUser(t *testing.T, userID string) []SyncMessageItem {
	t.Helper()
	req := httptest.NewRequest(http.MethodGet, "/chat/sync?me="+userID, nil)
	req.Header.Set("Authorization", "Bearer "+makeTestJWT(t, userID))
	rr := httptest.NewRecorder()
	ChatSyncHandler(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("sync returned %d: %s", rr.Code, rr.Body.String())
	}
	var list []SyncMessageItem
	if err := json.Unmarshal(rr.Body.Bytes(), &list); err != nil {
		t.Fatalf("failed to decode sync list: %v", err)
	}
	return list
}

func TestChatClearHandler_SelfOnlyAndForEveryone(t *testing.T) {
	setupTestDB(t)
	defer db.DB.Close()

	now := time.Now().UTC().Format(time.RFC3339)
	_, err := db.DB.Exec(
		`INSERT INTO messages (id, sender_id, recipient_id, payload, timestamp, is_delivered) VALUES
		 ('m1', 'u1', 'u2', 'hi u2', ?, 1),
		 ('m2', 'u2', 'u1', 'hi u1', ?, 1)`,
		now, now,
	)
	if err != nil {
		t.Fatalf("insert messages failed: %v", err)
	}

	// 1. u1 clears only for self
	body1, _ := json.Marshal(map[string]interface{}{"peer_id": "u2", "for_everyone": false})
	req1 := httptest.NewRequest(http.MethodPost, "/chat/clear", bytes.NewReader(body1))
	req1.Header.Set("Authorization", "Bearer "+makeTestJWT(t, "u1"))
	rr1 := httptest.NewRecorder()
	ChatClearHandler(rr1, req1)
	if rr1.Code != http.StatusOK {
		t.Fatalf("clear self returned %d: %s", rr1.Code, rr1.Body.String())
	}

	if got := len(syncMessagesForUser(t, "u1")); got != 0 {
		t.Fatalf("expected 0 messages for u1 after self-clear, got %d", got)
	}
	if got := len(syncMessagesForUser(t, "u2")); got != 2 {
		t.Fatalf("expected 2 messages still visible for u2 after u1 self-clear, got %d", got)
	}

	// 2. u2 clears for everyone
	body2, _ := json.Marshal(map[string]interface{}{"peer_id": "u1", "for_everyone": true})
	req2 := httptest.NewRequest(http.MethodPost, "/chat/clear", bytes.NewReader(body2))
	req2.Header.Set("Authorization", "Bearer "+makeTestJWT(t, "u2"))
	rr2 := httptest.NewRecorder()
	ChatClearHandler(rr2, req2)
	if rr2.Code != http.StatusOK {
		t.Fatalf("clear for everyone returned %d: %s", rr2.Code, rr2.Body.String())
	}

	if got := len(syncMessagesForUser(t, "u2")); got != 0 {
		t.Fatalf("expected 0 messages for u2 after for_everyone clear, got %d", got)
	}
	if got := len(syncMessagesForUser(t, "u1")); got != 0 {
		t.Fatalf("expected 0 messages for u1 after for_everyone clear, got %d", got)
	}

	// 3. Clearing bot chat wipes bot memory (loadBotChatHistory) even if for_everyone=false
	_, err = db.DB.Exec(
		`INSERT INTO messages (id, sender_id, recipient_id, payload, timestamp, is_delivered) VALUES
		 ('mb1', 'u1', 'bot', 'remember me', ?, 1),
		 ('mb2', 'bot', 'u1', 'sure thing', ?, 1)`,
		now, now,
	)
	if err != nil {
		t.Fatalf("insert bot messages failed: %v", err)
	}
	bodyBot, _ := json.Marshal(map[string]interface{}{"peer_id": "bot", "for_everyone": false})
	reqBot := httptest.NewRequest(http.MethodPost, "/chat/clear", bytes.NewReader(bodyBot))
	reqBot.Header.Set("Authorization", "Bearer "+makeTestJWT(t, "u1"))
	rrBot := httptest.NewRecorder()
	ChatClearHandler(rrBot, reqBot)
	if rrBot.Code != http.StatusOK {
		t.Fatalf("clear bot returned %d: %s", rrBot.Code, rrBot.Body.String())
	}
	if hist := loadBotChatHistory("u1", 8); len(hist) != 0 {
		t.Fatalf("expected empty bot history after clear, got %d items", len(hist))
	}
}
