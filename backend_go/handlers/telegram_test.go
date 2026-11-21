package handlers

import (
	"archive/zip"
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"musicmatch-backend/db"
)

func setupTelegramTestDB(t *testing.T) func() {
	t.Helper()
	tmpDir := t.TempDir()
	dbPath := filepath.Join(tmpDir, "test_tg.db")
	if err := db.InitDB(dbPath); err != nil {
		t.Fatalf("InitDB failed: %v", err)
	}
	return func() {
		if db.DB != nil {
			_ = db.DB.Close()
		}
	}
}

func makeTestJWTForUser(userID string) string {
	tok, _ := createToken(userID, "tg@test.local")
	return tok
}

func TestTelegramLinkTokenConsumeAndExpiry(t *testing.T) {
	cleanup := setupTelegramTestDB(t)
	defer cleanup()

	token := "tok_valid_123"
	if err := db.CreateTelegramLinkToken(token, "u_tg_1", time.Now().Add(5*time.Minute).Unix()); err != nil {
		t.Fatalf("CreateTelegramLinkToken failed: %v", err)
	}

	uid, ok := db.ConsumeTelegramLinkToken(token)
	if !ok || uid != "u_tg_1" {
		t.Fatalf("expected (u_tg_1, true), got (%q, %v)", uid, ok)
	}

	// Повторное использование должно быть запрещено (одноразовый токен)
	if _, ok2 := db.ConsumeTelegramLinkToken(token); ok2 {
		t.Fatalf("expected consumed token to be rejected on second use")
	}

	// Протухший токен должен отклоняться
	expiredTok := "tok_expired_456"
	if err := db.CreateTelegramLinkToken(expiredTok, "u_tg_1", time.Now().Add(-10*time.Second).Unix()); err != nil {
		t.Fatalf("CreateTelegramLinkToken expired failed: %v", err)
	}
	if _, okExp := db.ConsumeTelegramLinkToken(expiredTok); okExp {
		t.Fatalf("expected expired token to be rejected")
	}
}

func TestTelegramAudioCacheRoundTrip(t *testing.T) {
	cleanup := setupTelegramTestDB(t)
	defer cleanup()

	if got := db.GetTelegramCachedFileID("vid_1"); got != "" {
		t.Fatalf("expected empty file_id initially, got %q", got)
	}
	db.SaveTelegramCachedFileID("vid_1", "CQACAgIAAxkBA_test")
	if got := db.GetTelegramCachedFileID("vid_1"); got != "CQACAgIAAxkBA_test" {
		t.Fatalf("expected saved file_id, got %q", got)
	}
	db.DeleteTelegramCachedFileID("vid_1")
	if got := db.GetTelegramCachedFileID("vid_1"); got != "" {
		t.Fatalf("expected empty file_id after delete, got %q", got)
	}
}

func TestTelegramHandlersFlow(t *testing.T) {
	cleanup := setupTelegramTestDB(t)
	defer cleanup()

	_, _ = db.DB.Exec("INSERT INTO users (id, email, username, hashed_password) VALUES (?, ?, ?, ?)",
		"user-tg-1", "tg@test.local", "tg_tester", "hash")

	tgMu.Lock()
	origTok, origUser := tgBotToken, tgBotUsername
	tgBotToken = "dummy_token_for_unit_test"
	tgBotUsername = "Tech23123_bot"
	tgMu.Unlock()
	defer func() {
		tgMu.Lock()
		tgBotToken, tgBotUsername = origTok, origUser
		tgMu.Unlock()
	}()

	jwtTok := makeTestJWTForUser("user-tg-1")

	// 1. POST /telegram/link
	req := httptest.NewRequest(http.MethodPost, "/telegram/link", nil)
	req.Header.Set("Authorization", "Bearer "+jwtTok)
	rec := httptest.NewRecorder()
	TelegramLinkHandler(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200 on POST /telegram/link, got %d: %s", rec.Code, rec.Body.String())
	}
	var linkResp map[string]string
	if err := json.Unmarshal(rec.Body.Bytes(), &linkResp); err != nil {
		t.Fatalf("bad JSON: %v", err)
	}
	if !strings.HasPrefix(linkResp["url"], "https://t.me/Tech23123_bot?start=") || linkResp["deep_link_token"] == "" {
		t.Fatalf("unexpected link response: %+v", linkResp)
	}

	// 2. POST /telegram/send-track без привязки -> 400
	sendReq := httptest.NewRequest(http.MethodPost, "/telegram/send-track", bytes.NewBufferString(`{"video_id":"abc123"}`))
	sendReq.Header.Set("Authorization", "Bearer "+jwtTok)
	sendRec := httptest.NewRecorder()
	TelegramSendTrackHandler(sendRec, sendReq)
	if sendRec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 when unlinked, got %d: %s", sendRec.Code, sendRec.Body.String())
	}

	// 3. Привязываем через chat_id и проверяем GET /telegram/status
	if err := db.SaveTelegramLink("user-tg-1", 987654321, "my_tg_nick"); err != nil {
		t.Fatalf("SaveTelegramLink failed: %v", err)
	}
	statReq := httptest.NewRequest(http.MethodGet, "/telegram/status", nil)
	statReq.Header.Set("Authorization", "Bearer "+jwtTok)
	statRec := httptest.NewRecorder()
	TelegramStatusHandler(statRec, statReq)
	if statRec.Code != http.StatusOK {
		t.Fatalf("expected 200 on GET /telegram/status, got %d", statRec.Code)
	}
	var stat map[string]interface{}
	_ = json.Unmarshal(statRec.Body.Bytes(), &stat)
	if stat["linked"] != true || stat["tg_username"] != "my_tg_nick" || stat["linked_at"] == "" {
		t.Fatalf("unexpected status payload: %+v", stat)
	}

	// 4. Валидация пустого плейлиста -> 400
	plReq := httptest.NewRequest(http.MethodPost, "/telegram/send-playlist", bytes.NewBufferString(`{"name":"Empty","tracks":[]}`))
	plReq.Header.Set("Authorization", "Bearer "+jwtTok)
	plRec := httptest.NewRecorder()
	TelegramSendPlaylistHandler(plRec, plReq)
	if plRec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 on empty playlist, got %d", plRec.Code)
	}

	// 5. DELETE /telegram/link -> отвязывает аккаунт
	delReq := httptest.NewRequest(http.MethodDelete, "/telegram/link", nil)
	delReq.Header.Set("Authorization", "Bearer "+jwtTok)
	delRec := httptest.NewRecorder()
	TelegramLinkHandler(delRec, delReq)
	if delRec.Code != http.StatusOK {
		t.Fatalf("expected 200 on DELETE /telegram/link, got %d", delRec.Code)
	}
	if _, _, linked := db.GetTelegramLink("user-tg-1"); linked {
		t.Fatalf("expected link to be deleted")
	}
}

func TestFormatTelegramAPIError(t *testing.T) {
	msg403 := formatTelegramAPIError(http.StatusForbidden, `{"description":"Forbidden: bot was blocked by the user"}`, "Tech23123_bot")
	if !strings.Contains(msg403, "@Tech23123_bot") || !strings.Contains(msg403, "Start") {
		t.Fatalf("unexpected 403 error message: %s", msg403)
	}
	msg413 := formatTelegramAPIError(http.StatusRequestEntityTooLarge, "Request Entity Too Large", "Tech23123_bot")
	if !strings.Contains(msg413, "49") {
		t.Fatalf("unexpected 413 error message: %s", msg413)
	}
	msg429 := formatTelegramAPIError(http.StatusTooManyRequests, "Too Many Requests", "Tech23123_bot")
	if !strings.Contains(msg429, "частые") {
		t.Fatalf("unexpected 429 error message: %s", msg429)
	}
	_ = os.Setenv("APP_PUBLIC_URL", "")
	if got := getPublicAppURL(); got != defaultPublicAppURL {
		t.Fatalf("expected defaultPublicAppURL, got %q", got)
	}
}

func TestIsMP4OrMP3HeaderAndFallbackQueries(t *testing.T) {
	if !isMP4OrMP3Header([]byte{0x00, 0x00, 0x00, 0x20, 'f', 't', 'y', 'p', 'M', '4', 'A', ' '}) {
		t.Fatalf("expected valid m4a ftyp header")
	}
	if !isMP4OrMP3Header([]byte{'I', 'D', '3', 0x03, 0x00}) {
		t.Fatalf("expected valid mp3 ID3 header")
	}
	if !isMP4OrMP3Header([]byte{0xFF, 0xFB, 0x90, 0x64}) {
		t.Fatalf("expected valid mp3 frame sync header")
	}
	if isMP4OrMP3Header([]byte{0x1A, 0x45, 0xDF, 0xA3, 0x9F}) {
		t.Fatalf("expected webm/ebml header to be detected as non-mp4/mp3")
	}

	qs := buildSoundCloudFallbackQueries("Jangan Paksa Rindu", "Ifan Seventeen", "Jangan Paksa Rindu", "Ifan Seventeen - Topic")
	if len(qs) < 2 || qs[0] != "Ifan Seventeen Jangan Paksa Rindu" {
		t.Fatalf("unexpected fallback queries: %+v", qs)
	}

	qsMulti := buildSoundCloudFallbackQueries("Udi Udi", "Aneesh, Sarkar и Hruday", "Udi Udi", "")
	foundPrimary := false
	for _, q := range qsMulti {
		if q == "Aneesh Udi Udi" {
			foundPrimary = true
		}
	}
	if !foundPrimary {
		t.Fatalf("expected primary artist query in %+v", qsMulti)
	}

	qsTopic := buildSoundCloudFallbackQueries("Струна", "", "Струна", "Юта - Topic")
	if len(qsTopic) == 0 || qsTopic[0] != "Юта Струна" {
		t.Fatalf("expected cleaned Topic artist query first, got %+v", qsTopic)
	}
}

func TestProbeDirectAudioURL(t *testing.T) {
	// Эмулируем googlevideo-ссылку, которая отдаёт 206 по Range, но 403 по обычному GET
	rangeOnlySrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Range") != "" {
			w.Header().Set("Content-Type", "video/mp4")
			w.WriteHeader(http.StatusPartialContent)
			_, _ = w.Write([]byte("0123456789abcdef"))
			return
		}
		w.WriteHeader(http.StatusForbidden)
	}))
	defer rangeOnlySrv.Close()
	if probeDirectAudioURL(rangeOnlySrv.URL) {
		t.Fatalf("expected range-only 403 URL to fail plain-GET probe")
	}

	// Ссылка с mime=video в query должна сразу отклоняться
	if probeDirectAudioURL("https://rr1---sn.googlevideo.com/videoplayback?mime=video%2Fmp4") {
		t.Fatalf("expected mime=video URL to be rejected")
	}

	// Валидный audio/mp4 поток на обычном GET должен проходить проверку
	goodAudioSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "audio/mp4")
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte("0123456789abcdef"))
	}))
	defer goodAudioSrv.Close()
	if !probeDirectAudioURL(goodAudioSrv.URL) {
		t.Fatalf("expected valid audio/mp4 200 URL to pass probe")
	}
}

func TestTelegramPlaylistTrackerAndZip(t *testing.T) {
	cleanup := setupTelegramTestDB(t)
	defer cleanup()

	tmpDir := t.TempDir()
	dbPath := filepath.Join(tmpDir, "test.db")
	_ = os.Setenv("DB_PATH", dbPath)
	defer os.Unsetenv("DB_PATH")
	cacheDir := getAudioCacheDir()
	_ = os.MkdirAll(cacheDir, 0755)
	_ = os.WriteFile(filepath.Join(cacheDir, "zip_vid_1.m4a"), make([]byte, 8192), 0644)

	var sentMsgCalled, editedMsgCalled, docZipEntries int
	mockTG := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		switch {
		case strings.HasSuffix(r.URL.Path, "/sendMessage"):
			sentMsgCalled++
			_, _ = w.Write([]byte(`{"ok":true,"result":{"message_id":777}}`))
		case strings.HasSuffix(r.URL.Path, "/editMessageText"):
			editedMsgCalled++
			_, _ = w.Write([]byte(`{"ok":true}`))
		case strings.HasSuffix(r.URL.Path, "/sendDocument"):
			if err := r.ParseMultipartForm(16 << 20); err == nil {
				if fh, _, err := r.FormFile("document"); err == nil {
					defer fh.Close()
					var buf bytes.Buffer
					_, _ = buf.ReadFrom(fh)
					if zr, err := zip.NewReader(bytes.NewReader(buf.Bytes()), int64(buf.Len())); err == nil {
						docZipEntries = len(zr.File)
					}
				}
			}
			_, _ = w.Write([]byte(`{"ok":true}`))
		default:
			_, _ = w.Write([]byte(`{"ok":true}`))
		}
	}))
	defer mockTG.Close()

	tgMu.Lock()
	origBase := tgAPIBaseURL
	tgAPIBaseURL = mockTG.URL
	tgMu.Unlock()
	defer func() {
		tgMu.Lock()
		tgAPIBaseURL = origBase
		tgMu.Unlock()
	}()

	items := []telegramTrackPayload{
		{VideoID: "zip_vid_1", Title: "Unravel", Artist: "TK"},
	}
	sessID := createTelegramPlaylistPrompt("tok123", 12345, "Test Anime", items)
	if sentMsgCalled != 1 || sessID == "" {
		t.Fatalf("expected createTelegramPlaylistPrompt to send 1 message, got %d (sess=%q)", sentMsgCalled, sessID)
	}

	runTelegramPlaylistSession(context.Background(), "tok123", sessID, "zip")
	if editedMsgCalled < 2 {
		t.Fatalf("expected live status edits, got %d", editedMsgCalled)
	}
	if docZipEntries != 1 {
		t.Fatalf("expected 1 audio entry in uploaded zip archive, got %d", docZipEntries)
	}
}
