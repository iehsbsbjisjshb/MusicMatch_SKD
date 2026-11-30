package handlers

import (
	"bytes"
	"encoding/json"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
	"time"

	"musicmatch-backend/db"
	"musicmatch-backend/middleware"
	"musicmatch-backend/models"

	"github.com/golang-jwt/jwt/v5"
)

func setupTestDB(t *testing.T) {
	t.Helper()
	// Use in-memory SQLite database with shared cache for testing
	err := db.InitDB("file::memory:?cache=shared&mode=memory")
	if err != nil {
		t.Fatalf("Failed to initialize test SQLite DB: %v", err)
	}
}

// -------------------------------------------------------------
// R1.1: WebSocket Origin Validation (CheckOrigin Whitelist)
// -------------------------------------------------------------
func TestWebSocketCheckOrigin_AllowedAndRejected(t *testing.T) {
	tests := []struct {
		name    string
		origin  string
		allowed bool
	}{
		{"Whitelisted Custom Domain", "https://musicmatch.bond", true},
		{"Whitelisted Custom Domain WWW", "https://www.musicmatch.bond", true},
		{"Custom Domain Spoof Attempt", "https://musicmatch.bond.evil.com", false},
		{"Whitelisted Frontend", "https://musicmatch.gribocekgrib810.workers.dev", true},
		{"Localhost Port 8000", "http://localhost:8000", true},
		{"Localhost Port 3000", "http://localhost:3000", true},
		{"127.0.0.1 Port 8080", "http://127.0.0.1:8080", true},
		{"Empty Origin (Non-browser/Mobile)", "", true},
		{"Rogue Cloudflare Worker", "https://evil-attacker.workers.dev", false},
		{"Rogue Pages", "https://attacker.pages.dev", false},
		{"Rogue Trycloudflare", "https://malicious.trycloudflare.com", false},
		{"External Attacker Domain", "https://attacker.com", false},
		{"Prefix Spoof Attempt", "https://musicmatch.gribocekgrib810.workers.dev.evil.com", false},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			req := httptest.NewRequest("GET", "/messaging/ws", nil)
			if tt.origin != "" {
				req.Header.Set("Origin", tt.origin)
			}
			result := upgrader.CheckOrigin(req)
			if result != tt.allowed {
				t.Errorf("CheckOrigin(%q) = %v, expected %v", tt.origin, result, tt.allowed)
			}
		})
	}
}

// -------------------------------------------------------------
// R1.2: Stored Message History Overwrite Prevention (ON CONFLICT DO NOTHING)
// -------------------------------------------------------------
func TestStoredMessageOverwrite_Prevented(t *testing.T) {
	setupTestDB(t)

	// Clean messages table
	db.DB.Exec("DELETE FROM messages")

	msgID := "msg_sec_id_1001"
	senderAlice := "user_alice_123"
	recipientBob := "user_bob_456"
	aliceOriginalText := "Alice sensitive message content"
	timestamp := time.Now().UTC().Format(time.RFC3339)

	// Alice sends legitimate message
	aliceMsg := models.WSMessage{
		Type:      "message",
		ID:        msgID,
		From:      senderAlice,
		To:        recipientBob,
		Payload:   aliceOriginalText,
		Timestamp: timestamp,
	}
	ChatHub.SendToUser(aliceMsg)

	// Verify Alice's message is stored
	var storedSender, storedPayload string
	err := db.DB.QueryRow("SELECT sender_id, payload FROM messages WHERE id = ?", msgID).Scan(&storedSender, &storedPayload)
	if err != nil {
		t.Fatalf("Failed to query inserted message: %v", err)
	}
	if storedSender != senderAlice || storedPayload != aliceOriginalText {
		t.Fatalf("Message was not stored correctly initially: sender=%s, payload=%s", storedSender, storedPayload)
	}

	// Attacker attempts to overwrite Alice's stored message using the same message ID
	attackerID := "user_attacker_999"
	tamperedPayload := "ATTACKER OVERWRITE CONTENT"
	attackerMsg := models.WSMessage{
		Type:      "message",
		ID:        msgID,
		From:      attackerID,
		To:        recipientBob,
		Payload:   tamperedPayload,
		Timestamp: timestamp,
	}
	ChatHub.SendToUser(attackerMsg)

	// Verify the database record was NOT overwritten
	var finalSender, finalPayload string
	err = db.DB.QueryRow("SELECT sender_id, payload FROM messages WHERE id = ?", msgID).Scan(&finalSender, &finalPayload)
	if err != nil {
		t.Fatalf("Failed to query message after tamper attempt: %v", err)
	}

	if finalSender != senderAlice {
		t.Errorf("VULNERABILITY DETECTED: Stored message sender was overwritten! Expected %s, got %s", senderAlice, finalSender)
	}
	if finalPayload != aliceOriginalText {
		t.Errorf("VULNERABILITY DETECTED: Stored message payload was overwritten! Expected %q, got %q", aliceOriginalText, finalPayload)
	}
}

// -------------------------------------------------------------
// R1.3: Hub Reconnection Race Condition & Channel Safety
// -------------------------------------------------------------
func TestHubReconnection_SessionTeardownRaceAndSafeSend(t *testing.T) {
	userID := "reconnect_test_user_777"

	client1 := &Client{
		UserID: userID,
		Send:   make(chan []byte, 10),
	}
	ChatHub.Register(client1)

	// Second client connects for same user (e.g. page refresh / new tab)
	client2 := &Client{
		UserID: userID,
		Send:   make(chan []byte, 10),
	}
	ChatHub.Register(client2)

	// Old connection disconnects and its defer triggers Unregister(client1)
	ChatHub.Unregister(client1)

	// Verify that client2 is STILL registered in Hub and was not disconnected
	ChatHub.RLock()
	activeSet, exists := ChatHub.clients[userID]
	_, client2Exists := activeSet[client2]
	_, client1Exists := activeSet[client1]
	ChatHub.RUnlock()

	if !exists || !client2Exists {
		t.Fatalf("Active client2 was erroneously removed when old client1 disconnected")
	}
	if client1Exists {
		t.Fatalf("Disconnected client1 was not removed from Hub")
	}

	// Verify SafeSend on active client succeeds without panic
	testData := []byte(`{"type":"ping"}`)
	if !client2.SafeSend(testData) {
		t.Errorf("SafeSend on active client failed")
	}

	// Verify SafeSend on closed client returns false and does not panic
	client1.Close()
	if client1.SafeSend(testData) {
		t.Errorf("SafeSend on closed client should return false")
	}

	// Cleanup client2
	ChatHub.Unregister(client2)
}

// -------------------------------------------------------------
// R1.4: Offline Message Goroutine Leak Elimination
// -------------------------------------------------------------
func TestOfflineMessage_NoGoroutineLeakAndBoundedPending(t *testing.T) {
	setupTestDB(t)

	offlineUserID := "offline_user_leak_test"
	initialGoroutines := runtime.NumGoroutine()

	// Send 30 messages to offline recipient
	for i := 0; i < 30; i++ {
		msg := models.WSMessage{
			Type:      "message",
			ID:        time.Now().Format("20060102150405.000000000"),
			From:      "sender_1",
			To:        offlineUserID,
			Payload:   "test payload",
			Timestamp: time.Now().UTC().Format(time.RFC3339),
		}
		ChatHub.SendToUser(msg)
	}

	time.Sleep(50 * time.Millisecond)
	currentGoroutines := runtime.NumGoroutine()

	// If 24h goroutines were spawned, goroutine count would spike by 30
	diff := currentGoroutines - initialGoroutines
	if diff > 10 {
		t.Errorf("Potential goroutine leak detected: initial=%d, current=%d, diff=%d",
			initialGoroutines, currentGoroutines, diff)
	}

	// Verify in-memory pending queue is capped at <= 50
	ChatHub.RLock()
	pendingCount := len(ChatHub.pending[offlineUserID])
	ChatHub.RUnlock()

	if pendingCount > 50 {
		t.Errorf("Pending queue exceeded maximum limit of 50: got %d", pendingCount)
	}
}

// -------------------------------------------------------------
// R1.5: WebSocket Message Rate Limiter
// -------------------------------------------------------------
func TestWSMessageLimiter(t *testing.T) {
	limiter := newWSMessageLimiter(5.0, 5.0)

	// First 5 messages allowed (burst)
	for i := 0; i < 5; i++ {
		if !limiter.Allow() {
			t.Errorf("Message %d should be allowed under burst capacity", i+1)
		}
	}

	// 6th immediate message exceeds capacity
	if limiter.Allow() {
		t.Errorf("6th immediate message should have been throttled")
	}

	// After waiting 250ms, at least 1 token should replenish (5 tokens/sec = 1 token per 200ms)
	time.Sleep(250 * time.Millisecond)
	if !limiter.Allow() {
		t.Errorf("Message should be allowed after token replenishment")
	}
}

// -------------------------------------------------------------
// R2.1: IDOR Elimination on /chat/sync
// -------------------------------------------------------------
func TestChatSync_IDORProtection(t *testing.T) {
	setupTestDB(t)

	victimID := "victim_user_uuid_111"
	attackerID := "attacker_user_uuid_222"

	// Insert message for victim
	db.DB.Exec(
		"INSERT INTO messages (id, sender_id, recipient_id, payload, timestamp, is_delivered) VALUES (?, ?, ?, ?, ?, ?)",
		"sync_test_id_1", "someone", victimID, "Victim secret chat message", time.Now().UTC().Format(time.RFC3339), 1,
	)

	// Scenario 1: Unauthenticated request without token -> 401
	req1 := httptest.NewRequest("GET", "/chat/sync?me="+victimID, nil)
	rec1 := httptest.NewRecorder()
	ChatSyncHandler(rec1, req1)
	if rec1.Code != http.StatusUnauthorized {
		t.Errorf("Expected 401 Unauthorized for unauthenticated sync, got %d", rec1.Code)
	}

	// Scenario 2: Attacker with valid JWT tries to read victim's messages -> 403 Forbidden
	attackerToken, err := createToken(attackerID, "attacker@test.com")
	if err != nil {
		t.Fatalf("Failed to create attacker token: %v", err)
	}

	req2 := httptest.NewRequest("GET", "/chat/sync?me="+victimID, nil)
	req2.Header.Set("Authorization", "Bearer "+attackerToken)
	rec2 := httptest.NewRecorder()
	ChatSyncHandler(rec2, req2)
	if rec2.Code != http.StatusForbidden {
		t.Errorf("IDOR VULNERABILITY: Attacker token was allowed to query ?me=%s! Got HTTP %d, expected 403", victimID, rec2.Code)
	}

	// Scenario 3: Victim with valid JWT accesses their own messages -> 200 OK
	victimToken, err := createToken(victimID, "victim@test.com")
	if err != nil {
		t.Fatalf("Failed to create victim token: %v", err)
	}

	req3 := httptest.NewRequest("GET", "/chat/sync?me="+victimID, nil)
	req3.Header.Set("Authorization", "Bearer "+victimToken)
	rec3 := httptest.NewRecorder()
	ChatSyncHandler(rec3, req3)
	if rec3.Code != http.StatusOK {
		t.Errorf("Expected 200 OK for legitimate user sync, got %d", rec3.Code)
	}

	var msgs []SyncMessageItem
	if err := json.Unmarshal(rec3.Body.Bytes(), &msgs); err != nil {
		t.Fatalf("Failed to parse sync response: %v", err)
	}
	if len(msgs) != 1 || msgs[0].Payload != "Victim secret chat message" {
		t.Errorf("Expected 1 message for victim, got %d", len(msgs))
	}
}

// -------------------------------------------------------------
// R2.2: IDOR Elimination on /chat/users (No ?me= fallback)
// -------------------------------------------------------------
func TestChatUsers_UnauthenticatedFallbackEliminated(t *testing.T) {
	setupTestDB(t)

	victimID := "victim_contacts_id"

	// Scenario 1: Request with ?me= but NO Authorization header -> 401 Unauthorized
	req1 := httptest.NewRequest("GET", "/chat/users?me="+victimID, nil)
	rec1 := httptest.NewRecorder()
	ChatUsersHandler(rec1, req1)
	if rec1.Code != http.StatusUnauthorized {
		t.Errorf("IDOR VULNERABILITY: /chat/users allowed unauthenticated ?me= fallback! Got HTTP %d, expected 401", rec1.Code)
	}

	// Scenario 2: Request with valid token -> 200 OK
	validToken, _ := createToken(victimID, "victim@test.com")
	req2 := httptest.NewRequest("GET", "/chat/users", nil)
	req2.Header.Set("Authorization", "Bearer "+validToken)
	rec2 := httptest.NewRecorder()
	ChatUsersHandler(rec2, req2)
	if rec2.Code != http.StatusOK {
		t.Errorf("Expected 200 OK with valid JWT, got %d", rec2.Code)
	}
}

// -------------------------------------------------------------
// R2.3: Authentication Enforcement on /chat/status
// -------------------------------------------------------------
func TestChatStatus_AuthEnforced(t *testing.T) {
	// Scenario 1: Unauthenticated request -> 401
	req1 := httptest.NewRequest("GET", "/chat/status?user_id=target_user", nil)
	rec1 := httptest.NewRecorder()
	ChatStatusHandler(rec1, req1)
	if rec1.Code != http.StatusUnauthorized {
		t.Errorf("Expected 401 Unauthorized for /chat/status without auth, got %d", rec1.Code)
	}

	// Scenario 2: Valid token -> 200
	validToken, _ := createToken("any_user", "any@test.com")
	req2 := httptest.NewRequest("GET", "/chat/status?user_id=target_user", nil)
	req2.Header.Set("Authorization", "Bearer "+validToken)
	rec2 := httptest.NewRecorder()
	ChatStatusHandler(rec2, req2)
	if rec2.Code != http.StatusOK {
		t.Errorf("Expected 200 OK for /chat/status with valid auth, got %d", rec2.Code)
	}
}

// -------------------------------------------------------------
// R2.4: HMAC Algorithm Enforcement in VerifyToken
// -------------------------------------------------------------
func TestVerifyToken_SigningMethodHMACCheck(t *testing.T) {
	// Test token with signing method "none" (algorithm confusion attack)
	claims := jwt.MapClaims{
		"sub": "attacker",
		"exp": time.Now().Add(1 * time.Hour).Unix(),
	}
	noneToken := jwt.NewWithClaims(jwt.SigningMethodNone, claims)
	tokenString, err := noneToken.SignedString(jwt.UnsafeAllowNoneSignatureType)
	if err != nil {
		t.Fatalf("Failed to create none-algorithm token: %v", err)
	}

	_, err = VerifyToken(tokenString)
	if err == nil {
		t.Errorf("SECURITY VULNERABILITY: VerifyToken accepted token signed with 'none' method!")
	}
	if !strings.Contains(err.Error(), "unexpected signing method") && !strings.Contains(err.Error(), "token is unauthorized") && !strings.Contains(err.Error(), "none") {
		t.Logf("VerifyToken rejected none-algorithm with expected error: %v", err)
	}
}

// -------------------------------------------------------------
// R3.1: Server-Side Payload Sanitization & Length Limits
// -------------------------------------------------------------
func TestServerPayloadSanitization(t *testing.T) {
	raw := "Hello \x00World\x01\x02\x08!\nNew line and \ttab are fine.\x7F"
	cleaned := sanitizeServerPayload(raw)

	if strings.Contains(cleaned, "\x00") {
		t.Errorf("Null bytes were not stripped by server payload sanitizer")
	}
	if strings.Contains(cleaned, "\x01") || strings.Contains(cleaned, "\x02") {
		t.Errorf("Non-printable control characters were not stripped")
	}
	if !strings.Contains(cleaned, "Hello World!") {
		t.Errorf("Printable content was corrupted: %q", cleaned)
	}
	if !strings.Contains(cleaned, "\nNew line and \ttab are fine.") {
		t.Errorf("Newlines or tabs were improperly stripped: %q", cleaned)
	}
}

// -------------------------------------------------------------
// R3.2: SQL LIKE Wildcard Escaping
// -------------------------------------------------------------
func TestChatUsers_SQLLIKEWildcardEscaped(t *testing.T) {
	setupTestDB(t)

	callerID := "caller_uuid_like"
	validToken, _ := createToken(callerID, "caller@test.com")

	// Insert test users
	db.DB.Exec("INSERT INTO users (id, email, username, hashed_password) VALUES (?, ?, ?, ?)",
		"u1", "u1@test.com", "percent%user", "hash")
	db.DB.Exec("INSERT INTO users (id, email, username, hashed_password) VALUES (?, ?, ?, ?)",
		"u2", "u2@test.com", "regularuser", "hash")

	// Query with wildcard "%"
	req := httptest.NewRequest("GET", "/chat/users?q=percent%25user", nil)
	req.Header.Set("Authorization", "Bearer "+validToken)
	rec := httptest.NewRecorder()
	ChatUsersHandler(rec, req)

	if rec.Code != http.StatusOK {
		t.Errorf("Expected 200 OK, got %d", rec.Code)
	}

	var users []UserChatInfo
	json.Unmarshal(rec.Body.Bytes(), &users)
	if len(users) != 1 || users[0].Username != "percent%user" {
		t.Errorf("LIKE search with escaped wildcard failed: expected 1 matching user, got %d", len(users))
	}
}

// -------------------------------------------------------------
// R4.1: Rate Limiter IP Extraction & Anti-Spoofing
// -------------------------------------------------------------
func TestRateLimiter_AntiSpoofing(t *testing.T) {
	// Scenario 1: Direct external connection (non-loopback) with spoofed X-Forwarded-For
	reqExternal := httptest.NewRequest("GET", "/health", nil)
	reqExternal.RemoteAddr = "203.0.113.195:45210"
	reqExternal.Header.Set("X-Forwarded-For", "10.0.0.99, 10.0.0.100")
	reqExternal.Header.Set("X-Real-IP", "10.0.0.99")

	ip1 := middleware.GetIP(reqExternal)
	if ip1 != "203.0.113.195" {
		t.Errorf("SPOOFING VULNERABILITY: External connection spoofed IP! Expected 203.0.113.195, got %s", ip1)
	}

	// Scenario 2: Connection from trusted loopback reverse proxy (Cloudflare Tunnel localhost)
	reqLoopback := httptest.NewRequest("GET", "/health", nil)
	reqLoopback.RemoteAddr = "127.0.0.1:54321"
	reqLoopback.Header.Set("CF-Connecting-IP", "198.51.100.42")
	reqLoopback.Header.Set("X-Forwarded-For", "198.51.100.42, 127.0.0.1")

	ip2 := middleware.GetIP(reqLoopback)
	if ip2 != "198.51.100.42" {
		t.Errorf("Loopback proxy IP extraction failed: expected 198.51.100.42, got %s", ip2)
	}
}

// -------------------------------------------------------------
// R5.3: Real Database Matching Candidates & Profile Update
// -------------------------------------------------------------
func TestMatching_RealUsersAndProfileUpdate(t *testing.T) {
	setupTestDB(t)

	db.DB.Exec("DELETE FROM users")
	db.DB.Exec("DELETE FROM user_profiles")

	// Insert two real users
	db.DB.Exec("INSERT INTO users (id, email, username, hashed_password, public_key) VALUES (?, ?, ?, ?, ?)",
		"user_a", "a@test.com", "alice_music", "hash", "pk_a")
	db.DB.Exec("INSERT INTO users (id, email, username, hashed_password, public_key) VALUES (?, ?, ?, ?, ?)",
		"user_b", "b@test.com", "bob_rocker", "hash", "pk_b")

	// Update profiles
	tokenA, _ := createToken("user_a", "a@test.com")
	bodyA := `{"age":24,"city":"Москва","bio":"Рок и инди","genres":["Инди-рок","Джаз"],"artists":["Arctic Monkeys","Radiohead"]}`
	reqProfA := httptest.NewRequest("POST", "/matching/profile", strings.NewReader(bodyA))
	reqProfA.Header.Set("Authorization", "Bearer "+tokenA)
	recProfA := httptest.NewRecorder()
	MatchProfileHandler(recProfA, reqProfA)
	if recProfA.Code != http.StatusOK {
		t.Fatalf("Expected 200 OK updating profile A, got %d", recProfA.Code)
	}

	tokenB, _ := createToken("user_b", "b@test.com")
	bodyB := `{"age":25,"city":"Санкт-Петербург","bio":"Люблю инди-рок","genres":["Инди-рок","Альтернатива"],"artists":["Arctic Monkeys"]}`
	reqProfB := httptest.NewRequest("POST", "/matching/profile", strings.NewReader(bodyB))
	reqProfB.Header.Set("Authorization", "Bearer "+tokenB)
	recProfB := httptest.NewRecorder()
	MatchProfileHandler(recProfB, reqProfB)
	if recProfB.Code != http.StatusOK {
		t.Fatalf("Expected 200 OK updating profile B, got %d", recProfB.Code)
	}

	// Query candidates for user_a
	reqCand := httptest.NewRequest("GET", "/matching/candidates/user_a", nil)
	reqCand.Header.Set("Authorization", "Bearer "+tokenA)
	recCand := httptest.NewRecorder()
	MatchCandidatesHandler(recCand, reqCand)
	if recCand.Code != http.StatusOK {
		t.Fatalf("Expected 200 OK querying candidates, got %d", recCand.Code)
	}

	var resp struct {
		UserID     string                   `json:"user_id"`
		Candidates []map[string]interface{} `json:"candidates"`
	}
	if err := json.Unmarshal(recCand.Body.Bytes(), &resp); err != nil {
		t.Fatalf("Failed to parse candidates JSON: %v", err)
	}

	foundBob := false
	for _, c := range resp.Candidates {
		if u, ok := c["user"].(map[string]interface{}); ok {
			if u["username"] == "bob_rocker" {
				foundBob = true
				break
			}
		}
	}
	if !foundBob {
		t.Errorf("Expected real registered user 'bob_rocker' in candidates list, got: %+v", resp.Candidates)
	}
}

// -------------------------------------------------------------
// R5.4: Matching Auth, Swipes, Mutual Matches & Public Key API
// -------------------------------------------------------------
func TestMatching_AuthSwipesAndPublicKey(t *testing.T) {
	setupTestDB(t)

	db.DB.Exec("DELETE FROM users")
	db.DB.Exec("DELETE FROM swipes")
	db.DB.Exec("DELETE FROM matches")

	// Unauthenticated /matching/candidates must fail with 401
	reqUnauth := httptest.NewRequest("GET", "/matching/candidates/user_a", nil)
	recUnauth := httptest.NewRecorder()
	MatchCandidatesHandler(recUnauth, reqUnauth)
	if recUnauth.Code != http.StatusUnauthorized {
		t.Errorf("Expected 401 Unauthorized for unauthenticated /matching/candidates, got %d", recUnauth.Code)
	}

	db.DB.Exec("INSERT INTO users (id, email, username, hashed_password) VALUES (?, ?, ?, ?)",
		"user_a", "a@test.com", "alice", "hash")
	db.DB.Exec("INSERT INTO users (id, email, username, hashed_password) VALUES (?, ?, ?, ?)",
		"user_b", "b@test.com", "bob", "hash")

	tokenA, _ := createToken("user_a", "a@test.com")
	tokenB, _ := createToken("user_b", "b@test.com")

	// Alice likes Bob -> not matched yet
	reqSwipe1 := httptest.NewRequest("POST", "/matching/swipe", strings.NewReader(`{"target_id":"user_b","action":"like"}`))
	reqSwipe1.Header.Set("Authorization", "Bearer "+tokenA)
	recSwipe1 := httptest.NewRecorder()
	MatchSwipeHandler(recSwipe1, reqSwipe1)
	if recSwipe1.Code != http.StatusOK {
		t.Fatalf("Expected 200 OK on swipe 1, got %d", recSwipe1.Code)
	}
	var sw1 map[string]interface{}
	json.Unmarshal(recSwipe1.Body.Bytes(), &sw1)
	if sw1["matched"] != false {
		t.Errorf("Expected matched=false before mutual like, got %v", sw1["matched"])
	}

	// Bob likes Alice -> mutual match!
	reqSwipe2 := httptest.NewRequest("POST", "/matching/swipe", strings.NewReader(`{"target_id":"user_a","action":"like"}`))
	reqSwipe2.Header.Set("Authorization", "Bearer "+tokenB)
	recSwipe2 := httptest.NewRecorder()
	MatchSwipeHandler(recSwipe2, reqSwipe2)
	if recSwipe2.Code != http.StatusOK {
		t.Fatalf("Expected 200 OK on swipe 2, got %d", recSwipe2.Code)
	}
	var sw2 map[string]interface{}
	json.Unmarshal(recSwipe2.Body.Bytes(), &sw2)
	if sw2["matched"] != true {
		t.Errorf("Expected matched=true on mutual like, got %v", sw2["matched"])
	}

	// Alice should no longer see Bob in /matching/candidates
	reqCandAfter := httptest.NewRequest("GET", "/matching/candidates/user_a", nil)
	reqCandAfter.Header.Set("Authorization", "Bearer "+tokenA)
	recCandAfter := httptest.NewRecorder()
	MatchCandidatesHandler(recCandAfter, reqCandAfter)
	var respAfter struct {
		Candidates []map[string]interface{} `json:"candidates"`
	}
	json.Unmarshal(recCandAfter.Body.Bytes(), &respAfter)
	for _, c := range respAfter.Candidates {
		if u, ok := c["user"].(map[string]interface{}); ok && u["id"] == "user_b" {
			t.Errorf("Swiped user_b should be excluded from candidates")
		}
	}

	// PublicKey update & retrieval (32 zero bytes base64)
	validKey := "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="
	reqPK := httptest.NewRequest("POST", "/auth/public-key", strings.NewReader(`{"public_key":"`+validKey+`"}`))
	reqPK.Header.Set("Authorization", "Bearer "+tokenA)
	recPK := httptest.NewRecorder()
	PublicKeyHandler(recPK, reqPK)
	if recPK.Code != http.StatusOK {
		t.Fatalf("Expected 200 OK on /auth/public-key POST, got %d", recPK.Code)
	}

	reqGetPK := httptest.NewRequest("GET", "/auth/public-key?user_id=user_a", nil)
	reqGetPK.Header.Set("Authorization", "Bearer "+tokenB)
	recGetPK := httptest.NewRecorder()
	PublicKeyHandler(recGetPK, reqGetPK)
	if recGetPK.Code != http.StatusOK {
		t.Fatalf("Expected 200 OK on /auth/public-key GET, got %d", recGetPK.Code)
	}
	var pkResp map[string]string
	json.Unmarshal(recGetPK.Body.Bytes(), &pkResp)
	if pkResp["public_key"] != validKey {
		t.Errorf("Expected public_key %s, got %s", validKey, pkResp["public_key"])
	}
}

// -------------------------------------------------------------
// R5.5: Security Hardening Regression Tests (URL Token, Profile XSS/SSRF, Key Validation)
// -------------------------------------------------------------
func TestSecurityHardening_QueryTokenAndProfileValidation(t *testing.T) {
	setupTestDB(t)

	token, _ := createToken("sec_user_1", "sec@test.com")

	// 1. Query-string ?token= must be rejected on HTTP endpoints (prevent token leakage in logs)
	reqMeQuery := httptest.NewRequest("GET", "/auth/me?token="+token, nil)
	recMeQuery := httptest.NewRecorder()
	MeHandler(recMeQuery, reqMeQuery)
	if recMeQuery.Code != http.StatusUnauthorized {
		t.Errorf("Expected 401 when passing JWT via ?token= on /auth/me, got %d", recMeQuery.Code)
	}

	reqUsersQuery := httptest.NewRequest("GET", "/chat/users?token="+token, nil)
	recUsersQuery := httptest.NewRecorder()
	ChatUsersHandler(recUsersQuery, reqUsersQuery)
	if recUsersQuery.Code != http.StatusUnauthorized {
		t.Errorf("Expected 401 when passing JWT via ?token= on /chat/users, got %d", recUsersQuery.Code)
	}

	// 2. Dangerous avatar_url scheme (javascript:/http:) must be rejected
	reqBadAvatar := httptest.NewRequest("POST", "/matching/profile", strings.NewReader(`{"age":22,"avatar_url":"javascript:alert(1)","genres":["Rock"]}`))
	reqBadAvatar.Header.Set("Authorization", "Bearer "+token)
	recBadAvatar := httptest.NewRecorder()
	MatchProfileHandler(recBadAvatar, reqBadAvatar)
	if recBadAvatar.Code != http.StatusBadRequest {
		t.Errorf("Expected 400 Bad Request for javascript: avatar_url, got %d", recBadAvatar.Code)
	}

	// 3. Invalid X25519 public_key during registration must be rejected
	reqBadReg := httptest.NewRequest("POST", "/auth/register", strings.NewReader(`{"email":"validuser99@gmail.com","username":"validuser99","password":"Password123!","public_key":"not-valid-base64-key"}`))
	recBadReg := httptest.NewRecorder()
	RegisterHandler(recBadReg, reqBadReg)
	if recBadReg.Code != http.StatusBadRequest {
		t.Errorf("Expected 400 Bad Request for invalid public_key on register, got %d", recBadReg.Code)
	}
}

// -------------------------------------------------------------
// R4.2: Rate Limiter Memory Bounding
// -------------------------------------------------------------
func TestIPRateLimiter_MemoryBounded(t *testing.T) {
	limiter := middleware.NewIPRateLimiter(10.0, 10.0)
	limiter.SetMaxClients(5) // Set low cap for test

	// Simulate 20 unique IPs flooding the limiter
	for i := 0; i < 20; i++ {
		fakeIP := "192.168.1." + string(rune('0'+i))
		limiter.Allow(fakeIP)
	}

	// Client count should NOT exceed capacity
	count := limiter.ClientCount()
	if count > 5 {
		t.Errorf("Rate limiter map exceeded maximum memory capacity: count=%d, max=5", count)
	}
}

// -------------------------------------------------------------
// R4.3: Strict CORS and Security Headers
// -------------------------------------------------------------
func TestCORS_StrictWhitelistAndHeaders(t *testing.T) {
	tests := []struct {
		origin  string
		allowed bool
	}{
		{"https://musicmatch.gribocekgrib810.workers.dev", true},
		{"http://localhost:8000", true},
		{"http://127.0.0.1:3000", true},
		{"https://evil.workers.dev", false},
		{"https://attacker.pages.dev", false},
	}

	for _, tt := range tests {
		allowed := IsOriginAllowed(tt.origin)
		if allowed != tt.allowed {
			t.Errorf("IsOriginAllowed(%q) = %v, expected %v", tt.origin, allowed, tt.allowed)
		}
	}
}

// -------------------------------------------------------------
// R5.1: Track Likes API (Auth Required, Toggle & List)
// -------------------------------------------------------------
func TestMusicLike_AuthToggleListAndUnlike(t *testing.T) {
	setupTestDB(t)
	db.DB.Exec("DELETE FROM liked_tracks")

	userID := "like_user_1"
	token, err := createToken(userID, "likeuser@test.com")
	if err != nil {
		t.Fatalf("Failed to create token: %v", err)
	}

	// 1. Unauthenticated POST /music/like -> 401
	reqUnauth := httptest.NewRequest("POST", "/music/like", strings.NewReader(`{"track":{"id":"vid123","title":"Song"}}`))
	recUnauth := httptest.NewRecorder()
	MusicLikeHandler(recUnauth, reqUnauth)
	if recUnauth.Code != http.StatusUnauthorized {
		t.Errorf("Expected 401 on unauthenticated POST /music/like, got %d", recUnauth.Code)
	}

	// 2. Unauthenticated GET /music/likes -> 401
	reqListUnauth := httptest.NewRequest("GET", "/music/likes", nil)
	recListUnauth := httptest.NewRecorder()
	MusicLikesHandler(recListUnauth, reqListUnauth)
	if recListUnauth.Code != http.StatusUnauthorized {
		t.Errorf("Expected 401 on unauthenticated GET /music/likes, got %d", recListUnauth.Code)
	}

	// 3. Authenticated Like track -> 200 & liked=true
	reqLike := httptest.NewRequest("POST", "/music/like", strings.NewReader(`{"track":{"id":"vid123","title":"Nightcall","artist":"Kavinsky","videoId":"vid123","duration_seconds":258,"source":"youtube"}}`))
	reqLike.Header.Set("Authorization", "Bearer "+token)
	recLike := httptest.NewRecorder()
	MusicLikeHandler(recLike, reqLike)
	if recLike.Code != http.StatusOK {
		t.Fatalf("Expected 200 OK on POST /music/like, got %d: %s", recLike.Code, recLike.Body.String())
	}
	var likeResp map[string]interface{}
	if err := json.Unmarshal(recLike.Body.Bytes(), &likeResp); err != nil || likeResp["liked"] != true {
		t.Fatalf("Expected liked=true, got %v", likeResp)
	}

	// 4. GET /music/likes returns the track
	reqList := httptest.NewRequest("GET", "/music/likes", nil)
	reqList.Header.Set("Authorization", "Bearer "+token)
	recList := httptest.NewRecorder()
	MusicLikesHandler(recList, reqList)
	if recList.Code != http.StatusOK {
		t.Fatalf("Expected 200 OK on GET /music/likes, got %d", recList.Code)
	}
	var listResp struct {
		Tracks []models.Track `json:"tracks"`
	}
	if err := json.Unmarshal(recList.Body.Bytes(), &listResp); err != nil {
		t.Fatalf("Failed to decode /music/likes: %v", err)
	}
	if len(listResp.Tracks) != 1 || listResp.Tracks[0].ID != "vid123" || listResp.Tracks[0].Title != "Nightcall" {
		t.Fatalf("Unexpected liked tracks list: %+v", listResp.Tracks)
	}

	// 5. Toggle POST /music/like again -> unlikes
	reqUnlike := httptest.NewRequest("POST", "/music/like", strings.NewReader(`{"track":{"id":"vid123"}}`))
	reqUnlike.Header.Set("Authorization", "Bearer "+token)
	recUnlike := httptest.NewRecorder()
	MusicLikeHandler(recUnlike, reqUnlike)
	if err := json.Unmarshal(recUnlike.Body.Bytes(), &likeResp); err != nil || likeResp["liked"] != false {
		t.Fatalf("Expected liked=false on toggle, got %v", likeResp)
	}
}

// -------------------------------------------------------------
// R5.2: Peer Profile Viewing in Chat (/matching/profile?user_id=...)
// -------------------------------------------------------------
func TestMatchingProfile_PeerViewAndMatchScore(t *testing.T) {
	setupTestDB(t)
	db.DB.Exec("DELETE FROM users WHERE id IN ('prof_me', 'prof_peer')")
	db.DB.Exec("DELETE FROM user_profiles WHERE user_id IN ('prof_me', 'prof_peer')")

	db.DB.Exec("INSERT INTO users (id, email, username, hashed_password, display_name) VALUES ('prof_me', 'me@test.com', 'me_user', 'h', 'Me Name')")
	db.DB.Exec("INSERT INTO users (id, email, username, hashed_password, display_name) VALUES ('prof_peer', 'peer@test.com', 'peer_user', 'h', 'Peer Name')")
	db.DB.Exec(`INSERT INTO user_profiles (user_id, age, city, bio, goal, genres_json, artists_json, is_active) VALUES ('prof_me', 24, 'Moscow', 'Bio1', 'Find partner', '["rock","synthwave"]', '["Kavinsky"]', 1)`)
	db.DB.Exec(`INSERT INTO user_profiles (user_id, age, city, bio, goal, genres_json, artists_json, is_active) VALUES ('prof_peer', 23, 'SPb', 'Bio2', 'Listen music', '["synthwave","pop"]', '["Kavinsky"]', 1)`)

	// Unauthenticated -> 401
	reqUnauth := httptest.NewRequest("GET", "/matching/profile?user_id=prof_peer", nil)
	recUnauth := httptest.NewRecorder()
	MatchProfileHandler(recUnauth, reqUnauth)
	if recUnauth.Code != http.StatusUnauthorized {
		t.Errorf("Expected 401 for unauthenticated peer profile view, got %d", recUnauth.Code)
	}

	// Authenticated -> 200 with match_score and common genres/artists
	token, _ := createToken("prof_me", "me@test.com")
	reqAuth := httptest.NewRequest("GET", "/matching/profile?user_id=prof_peer", nil)
	reqAuth.Header.Set("Authorization", "Bearer "+token)
	recAuth := httptest.NewRecorder()
	MatchProfileHandler(recAuth, reqAuth)
	if recAuth.Code != http.StatusOK {
		t.Fatalf("Expected 200 OK for peer profile, got %d: %s", recAuth.Code, recAuth.Body.String())
	}

	var resp map[string]interface{}
	if err := json.Unmarshal(recAuth.Body.Bytes(), &resp); err != nil {
		t.Fatalf("Failed to parse peer profile JSON: %v", err)
	}
	if resp["username"] != "peer_user" || resp["city"] != "SPb" || resp["goal"] != "Listen music" {
		t.Errorf("Unexpected peer profile fields: %+v", resp)
	}
	score, ok := resp["match_score"].(float64)
	if !ok || score <= 0 {
		t.Errorf("Expected positive match_score, got %v", resp["match_score"])
	}
}

// -------------------------------------------------------------
// R5.3: Chat File Upload Extension Whitelist & HMAC Signed Serving
// -------------------------------------------------------------
func TestChatUploadAndServe_SecurityAndSignature(t *testing.T) {
	setupTestDB(t)
	db.DB.Exec("DELETE FROM chat_files")

	token, _ := createToken("upload_user_1", "uploader@test.com")

	// 1. Reject dangerous extension (.html)
	var badBody bytes.Buffer
	badWriter := multipart.NewWriter(&badBody)
	badPart, _ := badWriter.CreateFormFile("file", "xss.html")
	badPart.Write([]byte("<script>alert(1)</script>"))
	badWriter.Close()

	reqBad := httptest.NewRequest("POST", "/chat/upload", &badBody)
	reqBad.Header.Set("Authorization", "Bearer "+token)
	reqBad.Header.Set("Content-Type", badWriter.FormDataContentType())
	recBad := httptest.NewRecorder()
	ChatUploadHandler(recBad, reqBad)
	if recBad.Code != http.StatusBadRequest {
		t.Errorf("Expected 400 Bad Request for .html upload, got %d", recBad.Code)
	}

	// 2. Accept safe .txt document
	var goodBody bytes.Buffer
	goodWriter := multipart.NewWriter(&goodBody)
	goodPart, _ := goodWriter.CreateFormFile("file", "playlist_notes.txt")
	goodPart.Write([]byte("Favorite tracks list"))
	goodWriter.Close()

	reqGood := httptest.NewRequest("POST", "/chat/upload", &goodBody)
	reqGood.Header.Set("Authorization", "Bearer "+token)
	reqGood.Header.Set("Content-Type", goodWriter.FormDataContentType())
	recGood := httptest.NewRecorder()
	ChatUploadHandler(recGood, reqGood)
	if recGood.Code != http.StatusOK {
		t.Fatalf("Expected 200 OK for .txt upload, got %d: %s", recGood.Code, recGood.Body.String())
	}

	var upResp struct {
		FileID string `json:"file_id"`
		URL    string `json:"url"`
		Name   string `json:"name"`
	}
	if err := json.Unmarshal(recGood.Body.Bytes(), &upResp); err != nil {
		t.Fatalf("Failed to decode upload response: %v", err)
	}
	t.Cleanup(func() {
		_ = os.Remove(filepath.Join("chat_uploads", upResp.FileID+".txt"))
	})

	// 3. Reject unsigned GET /chat/files/{id} without Bearer token
	reqNoSig := httptest.NewRequest("GET", "/chat/files/"+upResp.FileID, nil)
	recNoSig := httptest.NewRecorder()
	ChatFileServeHandler(recNoSig, reqNoSig)
	if recNoSig.Code != http.StatusUnauthorized {
		t.Errorf("Expected 401 for unsigned /chat/files request, got %d", recNoSig.Code)
	}

	// 4. Serve with signed URL returned by upload handler
	reqSigned := httptest.NewRequest("GET", upResp.URL, nil)
	recSigned := httptest.NewRecorder()
	ChatFileServeHandler(recSigned, reqSigned)
	if recSigned.Code != http.StatusOK {
		t.Fatalf("Expected 200 OK for HMAC-signed /chat/files request, got %d", recSigned.Code)
	}
	if !strings.Contains(recSigned.Header().Get("Content-Disposition"), "attachment") {
		t.Errorf("Expected attachment Content-Disposition for document, got %q", recSigned.Header().Get("Content-Disposition"))
	}
}

// -------------------------------------------------------------
// R6.1: Matching Likes Received & Mutual Matches API
// -------------------------------------------------------------
func TestMatchingLikesReceived_AuthPendingAndMutualMatch(t *testing.T) {
	setupTestDB(t)
	db.DB.Exec("DELETE FROM swipes")
	db.DB.Exec("DELETE FROM matches")
	db.DB.Exec("DELETE FROM users WHERE id IN ('like_recv_me', 'like_recv_admirer')")
	db.DB.Exec("DELETE FROM user_profiles WHERE user_id IN ('like_recv_me', 'like_recv_admirer')")

	db.DB.Exec("INSERT INTO users (id, email, username, hashed_password, display_name) VALUES ('like_recv_me', 'me_lr@test.com', 'me_lr', 'h', 'Me')")
	db.DB.Exec("INSERT INTO users (id, email, username, hashed_password, display_name) VALUES ('like_recv_admirer', 'adm@test.com', 'admirer_u', 'h', 'Admirer')")
	db.DB.Exec(`INSERT INTO user_profiles (user_id, age, city, genres_json, artists_json, is_active) VALUES ('like_recv_me', 22, 'Moscow', '["rock"]', '["Muse"]', 1)`)
	db.DB.Exec(`INSERT INTO user_profiles (user_id, age, city, genres_json, artists_json, is_active) VALUES ('like_recv_admirer', 23, 'Moscow', '["rock"]', '["Muse"]', 1)`)

	// 1. Unauthenticated -> 401
	reqUnauth := httptest.NewRequest("GET", "/matching/likes-received", nil)
	recUnauth := httptest.NewRecorder()
	MatchLikesReceivedHandler(recUnauth, reqUnauth)
	if recUnauth.Code != http.StatusUnauthorized {
		t.Fatalf("Expected 401 on unauthenticated likes-received, got %d", recUnauth.Code)
	}

	// 2. Admirer superlikes me
	admToken, _ := createToken("like_recv_admirer", "adm@test.com")
	reqSwipe := httptest.NewRequest("POST", "/matching/swipe", strings.NewReader(`{"target_id":"like_recv_me","action":"superlike"}`))
	reqSwipe.Header.Set("Authorization", "Bearer "+admToken)
	recSwipe := httptest.NewRecorder()
	MatchSwipeHandler(recSwipe, reqSwipe)
	if recSwipe.Code != http.StatusOK {
		t.Fatalf("Expected 200 on swipe, got %d", recSwipe.Code)
	}

	// 3. I query likes-received -> 1 pending like, 0 matches
	meToken, _ := createToken("like_recv_me", "me_lr@test.com")
	reqRecv := httptest.NewRequest("GET", "/matching/likes-received", nil)
	reqRecv.Header.Set("Authorization", "Bearer "+meToken)
	recRecv := httptest.NewRecorder()
	MatchLikesReceivedHandler(recRecv, reqRecv)
	if recRecv.Code != http.StatusOK {
		t.Fatalf("Expected 200 on likes-received, got %d", recRecv.Code)
	}
	var resp1 struct {
		Likes        []map[string]interface{} `json:"likes"`
		Matches      []map[string]interface{} `json:"matches"`
		PendingCount int                      `json:"pending_count"`
	}
	if err := json.Unmarshal(recRecv.Body.Bytes(), &resp1); err != nil {
		t.Fatalf("Failed to parse likes-received: %v", err)
	}
	if resp1.PendingCount != 1 || len(resp1.Likes) != 1 || len(resp1.Matches) != 0 {
		t.Fatalf("Expected 1 pending like and 0 matches, got pending=%d likes=%d matches=%d", resp1.PendingCount, len(resp1.Likes), len(resp1.Matches))
	}

	// 4. I like admirer back -> moves to matches
	reqBack := httptest.NewRequest("POST", "/matching/swipe", strings.NewReader(`{"target_id":"like_recv_admirer","action":"like"}`))
	reqBack.Header.Set("Authorization", "Bearer "+meToken)
	recBack := httptest.NewRecorder()
	MatchSwipeHandler(recBack, reqBack)
	if !strings.Contains(recBack.Body.String(), `"matched":true`) {
		t.Fatalf("Expected mutual match=true, got %s", recBack.Body.String())
	}

	reqRecv2 := httptest.NewRequest("GET", "/matching/likes-received", nil)
	reqRecv2.Header.Set("Authorization", "Bearer "+meToken)
	recRecv2 := httptest.NewRecorder()
	MatchLikesReceivedHandler(recRecv2, reqRecv2)
	var resp2 struct {
		Likes        []map[string]interface{} `json:"likes"`
		Matches      []map[string]interface{} `json:"matches"`
		PendingCount int                      `json:"pending_count"`
	}
	_ = json.Unmarshal(recRecv2.Body.Bytes(), &resp2)
	if resp2.PendingCount != 0 || len(resp2.Matches) != 1 {
		t.Fatalf("Expected 0 pending and 1 mutual match, got pending=%d matches=%d", resp2.PendingCount, len(resp2.Matches))
	}
}

// -------------------------------------------------------------
// R6.2: Playlists Full CRUD, Reorder & Strict IDOR Protection
// -------------------------------------------------------------
func TestPlaylists_CRUDTracksReorderAndIDOR(t *testing.T) {
	setupTestDB(t)
	db.DB.Exec("DELETE FROM playlist_tracks")
	db.DB.Exec("DELETE FROM playlists")

	// 1. Unauthenticated -> 401
	reqUnauth := httptest.NewRequest("GET", "/playlists", nil)
	recUnauth := httptest.NewRecorder()
	PlaylistsHandler(recUnauth, reqUnauth)
	if recUnauth.Code != http.StatusUnauthorized {
		t.Fatalf("Expected 401 on unauthenticated GET /playlists, got %d", recUnauth.Code)
	}

	tokenA, _ := createToken("pl_user_a", "a@test.com")
	tokenB, _ := createToken("pl_user_b", "b@test.com")

	// 2. Create playlist as User A
	reqCreate := httptest.NewRequest("POST", "/playlists", strings.NewReader(`{"name":"Night Drive","description":"Synthwave mix","cover_color":"#00E5FF"}`))
	reqCreate.Header.Set("Authorization", "Bearer "+tokenA)
	recCreate := httptest.NewRecorder()
	PlaylistsHandler(recCreate, reqCreate)
	if recCreate.Code != http.StatusCreated {
		t.Fatalf("Expected 201 Created, got %d: %s", recCreate.Code, recCreate.Body.String())
	}
	var created playlistDTO
	if err := json.Unmarshal(recCreate.Body.Bytes(), &created); err != nil || created.ID == "" {
		t.Fatalf("Failed to parse created playlist: %v", err)
	}

	// 3. Add two tracks
	for _, body := range []string{
		`{"track":{"id":"t1","title":"Nightcall","artist":"Kavinsky","videoId":"t1","duration_seconds":258}}`,
		`{"track":{"id":"t2","title":"Blinding Lights","artist":"The Weeknd","videoId":"t2","duration_seconds":200}}`,
	} {
		reqAdd := httptest.NewRequest("POST", "/playlists/"+created.ID+"/tracks", strings.NewReader(body))
		reqAdd.Header.Set("Authorization", "Bearer "+tokenA)
		recAdd := httptest.NewRecorder()
		PlaylistItemHandler(recAdd, reqAdd)
		if recAdd.Code != http.StatusOK {
			t.Fatalf("Expected 200 adding track, got %d: %s", recAdd.Code, recAdd.Body.String())
		}
	}

	// 4. Reorder tracks [t2, t1]
	reqReorder := httptest.NewRequest("PUT", "/playlists/"+created.ID+"/reorder", strings.NewReader(`{"track_ids":["t2","t1"]}`))
	reqReorder.Header.Set("Authorization", "Bearer "+tokenA)
	recReorder := httptest.NewRecorder()
	PlaylistItemHandler(recReorder, reqReorder)
	var reordered playlistDTO
	_ = json.Unmarshal(recReorder.Body.Bytes(), &reordered)
	if len(reordered.Tracks) != 2 || reordered.Tracks[0].ID != "t2" || reordered.Tracks[1].ID != "t1" {
		t.Fatalf("Expected reordered tracks [t2, t1], got %+v", reordered.Tracks)
	}

	// 5. IDOR check: User B cannot read, edit, or delete User A's playlist
	reqIDOR := httptest.NewRequest("DELETE", "/playlists/"+created.ID, nil)
	reqIDOR.Header.Set("Authorization", "Bearer "+tokenB)
	recIDOR := httptest.NewRecorder()
	PlaylistItemHandler(recIDOR, reqIDOR)
	if recIDOR.Code != http.StatusNotFound {
		t.Fatalf("IDOR vulnerability: User B got HTTP %d deleting User A playlist", recIDOR.Code)
	}

	// 6. Rename playlist & delete track t2 as User A
	reqEdit := httptest.NewRequest("PUT", "/playlists/"+created.ID, strings.NewReader(`{"name":"Synth Classics"}`))
	reqEdit.Header.Set("Authorization", "Bearer "+tokenA)
	recEdit := httptest.NewRecorder()
	PlaylistItemHandler(recEdit, reqEdit)
	if recEdit.Code != http.StatusOK || !strings.Contains(recEdit.Body.String(), "Synth Classics") {
		t.Fatalf("Expected renamed playlist, got %d: %s", recEdit.Code, recEdit.Body.String())
	}

	reqDelTrack := httptest.NewRequest("DELETE", "/playlists/"+created.ID+"/tracks/t2", nil)
	reqDelTrack.Header.Set("Authorization", "Bearer "+tokenA)
	recDelTrack := httptest.NewRecorder()
	PlaylistItemHandler(recDelTrack, reqDelTrack)
	var afterDelTrack playlistDTO
	_ = json.Unmarshal(recDelTrack.Body.Bytes(), &afterDelTrack)
	if afterDelTrack.TrackCount != 1 || afterDelTrack.Tracks[0].ID != "t1" {
		t.Fatalf("Expected 1 remaining track t1, got %+v", afterDelTrack)
	}

	// 7. Delete playlist
	reqDel := httptest.NewRequest("DELETE", "/playlists/"+created.ID, nil)
	reqDel.Header.Set("Authorization", "Bearer "+tokenA)
	recDel := httptest.NewRecorder()
	PlaylistItemHandler(recDel, reqDel)
	if recDel.Code != http.StatusOK {
		t.Fatalf("Expected 200 deleting playlist, got %d", recDel.Code)
	}
}
