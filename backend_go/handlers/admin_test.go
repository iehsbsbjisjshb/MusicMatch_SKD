package handlers

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"

	"musicmatch-backend/db"
)

func TestAdminSecurityMetricsUsersBanDeleteAndDB(t *testing.T) {
	cleanup := setupTelegramTestDB(t)
	defer cleanup()

	_, _ = db.DB.Exec(
		"INSERT INTO users (id, email, username, hashed_password) VALUES (?, ?, ?, ?)",
		"owner-1", "owner@musicmatch.app", "owner", "secret_hash_1",
	)
	_, _ = db.DB.Exec(
		"INSERT INTO users (id, email, username, hashed_password) VALUES (?, ?, ?, ?)",
		"user-2", "victim@musicmatch.app", "victim", "secret_hash_2",
	)

	origEmails := os.Getenv("ADMIN_EMAILS")
	origIDs := os.Getenv("ADMIN_USER_IDS")
	origKey := os.Getenv("ADMIN_ACCESS_KEY")
	_ = os.Setenv("ADMIN_EMAILS", "owner@musicmatch.app")
	_ = os.Setenv("ADMIN_USER_IDS", "")
	_ = os.Setenv("ADMIN_ACCESS_KEY", "super_secret_owner_key_999")
	defer func() {
		_ = os.Setenv("ADMIN_EMAILS", origEmails)
		_ = os.Setenv("ADMIN_USER_IDS", origIDs)
		_ = os.Setenv("ADMIN_ACCESS_KEY", origKey)
	}()

	ownerJWT, _ := createToken("owner-1", "owner@musicmatch.app")
	victimJWT, _ := createToken("user-2", "victim@musicmatch.app")

	// 1. Посторонний пользователь без ключа должен получать 403 Forbidden
	reqForbidden := httptest.NewRequest(http.MethodGet, "/admin/metrics", nil)
	reqForbidden.Header.Set("Authorization", "Bearer "+victimJWT)
	recForbidden := httptest.NewRecorder()
	AdminMetricsHandler(recForbidden, reqForbidden)
	if recForbidden.Code != http.StatusForbidden {
		t.Fatalf("expected 403 for non-admin user, got %d", recForbidden.Code)
	}

	// 2. Посторонний пользователь с неверным ключом должен получать 403
	reqBadKey := httptest.NewRequest(http.MethodPost, "/admin/verify", bytes.NewBufferString(`{"admin_key":"wrong"}`))
	reqBadKey.Header.Set("Authorization", "Bearer "+victimJWT)
	recBadKey := httptest.NewRecorder()
	AdminVerifyHandler(recBadKey, reqBadKey)
	if recBadKey.Code != http.StatusForbidden {
		t.Fatalf("expected 403 for wrong admin key, got %d", recBadKey.Code)
	}

	// 3. Владелец получает метрики сервера (200)
	reqMetrics := httptest.NewRequest(http.MethodGet, "/admin/metrics", nil)
	reqMetrics.Header.Set("Authorization", "Bearer "+ownerJWT)
	recMetrics := httptest.NewRecorder()
	AdminMetricsHandler(recMetrics, reqMetrics)
	if recMetrics.Code != http.StatusOK || !strings.Contains(recMetrics.Body.String(), `"goroutines"`) {
		t.Fatalf("expected 200 with metrics for owner, got %d: %s", recMetrics.Code, recMetrics.Body.String())
	}

	// 4. Просмотр всех таблиц БД и строк таблицы users (без утечки hashed_password)
	reqTables := httptest.NewRequest(http.MethodGet, "/admin/db/tables", nil)
	reqTables.Header.Set("Authorization", "Bearer "+ownerJWT)
	recTables := httptest.NewRecorder()
	AdminDBTablesHandler(recTables, reqTables)
	if recTables.Code != http.StatusOK || !strings.Contains(recTables.Body.String(), `"users"`) {
		t.Fatalf("expected users table in /admin/db/tables, got %d: %s", recTables.Code, recTables.Body.String())
	}

	reqRows := httptest.NewRequest(http.MethodGet, "/admin/db/rows?table=users", nil)
	reqRows.Header.Set("Authorization", "Bearer "+ownerJWT)
	recRows := httptest.NewRecorder()
	AdminDBRowsHandler(recRows, reqRows)
	if recRows.Code != http.StatusOK || strings.Contains(recRows.Body.String(), "secret_hash_1") {
		t.Fatalf("hashed_password leaked or bad status %d: %s", recRows.Code, recRows.Body.String())
	}

	// 5. Бан пользователя user-2 -> его JWT мгновенно перестаёт работать
	reqBan := httptest.NewRequest(http.MethodPost, "/admin/users/ban", bytes.NewBufferString(`{"user_id":"user-2","banned":true,"reason":"Spam"}`))
	reqBan.Header.Set("Authorization", "Bearer "+ownerJWT)
	recBan := httptest.NewRecorder()
	AdminUserBanHandler(recBan, reqBan)
	if recBan.Code != http.StatusOK {
		t.Fatalf("expected 200 on ban, got %d: %s", recBan.Code, recBan.Body.String())
	}
	if banned, reason := db.IsUserBanned("user-2"); !banned || reason != "Spam" {
		t.Fatalf("expected user-2 banned with reason Spam, got (%v, %q)", banned, reason)
	}
	reqBannedAPI := httptest.NewRequest(http.MethodGet, "/admin/me", nil)
	reqBannedAPI.Header.Set("Authorization", "Bearer "+victimJWT)
	if got := extractBearerUserID(reqBannedAPI); got != "" {
		t.Fatalf("expected banned user's JWT to be rejected, got %q", got)
	}

	// 6. Удаление аккаунта user-2
	reqDel := httptest.NewRequest(http.MethodPost, "/admin/users/delete", bytes.NewBufferString(`{"user_id":"user-2"}`))
	reqDel.Header.Set("Authorization", "Bearer "+ownerJWT)
	recDel := httptest.NewRecorder()
	AdminUserDeleteHandler(recDel, reqDel)
	if recDel.Code != http.StatusOK {
		t.Fatalf("expected 200 on delete, got %d: %s", recDel.Code, recDel.Body.String())
	}
	var cnt int
	_ = db.DB.QueryRow("SELECT COUNT(*) FROM users WHERE id = 'user-2'").Scan(&cnt)
	if cnt != 0 {
		t.Fatalf("expected user-2 deleted, count=%d", cnt)
	}

	// 7. Проверка входа по X-Admin-Key без ADMIN_EMAILS
	_ = os.Setenv("ADMIN_EMAILS", "")
	var meResp map[string]interface{}
	reqMeKey := httptest.NewRequest(http.MethodGet, "/admin/me", nil)
	reqMeKey.Header.Set("Authorization", "Bearer "+ownerJWT)
	reqMeKey.Header.Set("X-Admin-Key", "super_secret_owner_key_999")
	recMeKey := httptest.NewRecorder()
	AdminMeHandler(recMeKey, reqMeKey)
	_ = json.Unmarshal(recMeKey.Body.Bytes(), &meResp)
	if meResp["is_admin"] != true {
		t.Fatalf("expected is_admin=true with valid X-Admin-Key, got %+v", meResp)
	}
}
