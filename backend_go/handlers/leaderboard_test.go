package handlers

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"musicmatch-backend/db"
)

func TestMusicLeaderboardAndListeningTime(t *testing.T) {
	cleanup := setupTelegramTestDB(t)
	defer cleanup()

	// Сбрасываем in-memory троттлинг между тестами
	listeningReportMu.Lock()
	listeningLastReport = make(map[string]time.Time)
	listeningReportMu.Unlock()

	_, _ = db.DB.Exec("INSERT INTO users (id, email, username, display_name, hashed_password, listening_seconds) VALUES (?, ?, ?, ?, ?, ?)",
		"u_lb_1", "a@test.local", "alice", "Алиса", "hash", 7200)
	_, _ = db.DB.Exec("INSERT INTO users (id, email, username, display_name, hashed_password, listening_seconds) VALUES (?, ?, ?, ?, ?, ?)",
		"u_lb_2", "b@test.local", "bob", "Боб", "hash", 3600)
	_, _ = db.DB.Exec("INSERT INTO user_profiles (user_id, genres_json) VALUES (?, ?)",
		"u_lb_1", `["Электроника","Рок"]`)

	// 1. POST /music/listening-time для Боба (+60 сек)
	tokBob := makeTestJWTForUser("u_lb_2")
	req := httptest.NewRequest(http.MethodPost, "/music/listening-time", bytes.NewBufferString(`{"seconds":60}`))
	req.Header.Set("Authorization", "Bearer "+tokBob)
	rec := httptest.NewRecorder()
	MusicListeningTimeHandler(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d: %s", rec.Code, rec.Body.String())
	}
	var postResp map[string]interface{}
	_ = json.Unmarshal(rec.Body.Bytes(), &postResp)
	if int64(postResp["total_seconds"].(float64)) != 3660 {
		t.Fatalf("expected 3660 total_seconds, got %+v", postResp)
	}

	// 2. GET /music/leaderboard?period=all
	req2 := httptest.NewRequest(http.MethodGet, "/music/leaderboard?period=all", nil)
	req2.Header.Set("Authorization", "Bearer "+tokBob)
	rec2 := httptest.NewRecorder()
	MusicLeaderboardHandler(rec2, req2)
	if rec2.Code != http.StatusOK {
		t.Fatalf("expected 200 on leaderboard, got %d: %s", rec2.Code, rec2.Body.String())
	}
	var lbResp struct {
		Period  string             `json:"period"`
		Entries []leaderboardEntry `json:"entries"`
		Me      *leaderboardEntry  `json:"me"`
		Gap     int64              `json:"next_rank_gap_seconds"`
	}
	if err := json.Unmarshal(rec2.Body.Bytes(), &lbResp); err != nil {
		t.Fatalf("bad json: %v", err)
	}
	if len(lbResp.Entries) != 2 || lbResp.Entries[0].UserID != "u_lb_1" || lbResp.Entries[0].TopGenre != "Электроника" {
		t.Fatalf("unexpected leaderboard entries: %+v", lbResp.Entries)
	}
	if lbResp.Me == nil || lbResp.Me.Rank != 2 || lbResp.Gap != 7200-3660 {
		t.Fatalf("unexpected me/gap: me=%+v gap=%d", lbResp.Me, lbResp.Gap)
	}

	// 3. GET /music/leaderboard?period=week (Боб слушал сегодня 60с, должен быть #1 за неделю)
	req3 := httptest.NewRequest(http.MethodGet, "/music/leaderboard?period=week", nil)
	req3.Header.Set("Authorization", "Bearer "+tokBob)
	rec3 := httptest.NewRecorder()
	MusicLeaderboardHandler(rec3, req3)
	if rec3.Code != http.StatusOK {
		t.Fatalf("expected 200 on week leaderboard, got %d", rec3.Code)
	}
	var weekResp struct {
		Entries []leaderboardEntry `json:"entries"`
	}
	_ = json.Unmarshal(rec3.Body.Bytes(), &weekResp)
	if len(weekResp.Entries) == 0 || weekResp.Entries[0].UserID != "u_lb_2" || weekResp.Entries[0].ListeningSeconds != 60 {
		t.Fatalf("expected Bob #1 with 60s on week leaderboard, got %+v", weekResp.Entries)
	}
}
