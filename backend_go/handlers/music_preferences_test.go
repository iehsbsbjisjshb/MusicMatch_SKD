package handlers

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"

	"musicmatch-backend/db"
	"musicmatch-backend/models"
)

func setupMusicPrefsTestDB(t *testing.T) func() {
	t.Helper()
	dbPath := filepath.Join(t.TempDir(), "test_music_prefs.db")
	if err := db.InitDB(dbPath); err != nil {
		t.Fatalf("InitDB failed: %v", err)
	}
	return func() {
		if db.DB != nil {
			_ = db.DB.Close()
		}
	}
}

func TestBuildRecommendationQueries(t *testing.T) {
	queries := buildRecommendationQueries(
		[]string{"🔥 Фонк", "🎸 Инди-рок", "🌊 Lo-Fi"},
		[]string{"Daft Punk", "Arctic Monkeys", "Radiohead"},
		[]string{"Daft Punk", "Kavinsky"},
	)
	want := []string{"Daft Punk", "Arctic Monkeys", "Фонк музыка", "Инди-рок музыка"}
	if !reflect.DeepEqual(queries, want) {
		t.Fatalf("buildRecommendationQueries() = %v, want %v", queries, want)
	}
}

func TestMusicPreferencesRoundTrip(t *testing.T) {
	cleanup := setupMusicPrefsTestDB(t)
	defer cleanup()

	token, _ := createToken("u_prefs_1", "prefs@test.local")

	// Unauthorized GET -> 401
	reqUnauth := httptest.NewRequest(http.MethodGet, "/music/preferences", nil)
	recUnauth := httptest.NewRecorder()
	MusicPreferencesHandler(recUnauth, reqUnauth)
	if recUnauth.Code != http.StatusUnauthorized {
		t.Fatalf("expected 401, got %d", recUnauth.Code)
	}

	// POST save preferences
	body := `{"genres":["🔥 Фонк","🌊 Lo-Fi"],"artists":["Daft Punk","Miyagi"]}`
	reqPost := httptest.NewRequest(http.MethodPost, "/music/preferences", strings.NewReader(body))
	reqPost.Header.Set("Authorization", "Bearer "+token)
	recPost := httptest.NewRecorder()
	MusicPreferencesHandler(recPost, reqPost)
	if recPost.Code != http.StatusOK {
		t.Fatalf("POST /music/preferences status = %d: %s", recPost.Code, recPost.Body.String())
	}

	// GET returns saved preferences
	reqGet := httptest.NewRequest(http.MethodGet, "/music/preferences", nil)
	reqGet.Header.Set("Authorization", "Bearer "+token)
	recGet := httptest.NewRecorder()
	MusicPreferencesHandler(recGet, reqGet)
	if recGet.Code != http.StatusOK {
		t.Fatalf("GET /music/preferences status = %d: %s", recGet.Code, recGet.Body.String())
	}

	var resp struct {
		Genres         []string `json:"genres"`
		Artists        []string `json:"artists"`
		HasPreferences bool     `json:"has_preferences"`
	}
	if err := json.NewDecoder(recGet.Body).Decode(&resp); err != nil {
		t.Fatalf("decode GET response failed: %v", err)
	}
	if !resp.HasPreferences || len(resp.Genres) != 2 || len(resp.Artists) != 2 {
		t.Fatalf("unexpected preferences response: %+v", resp)
	}
}

func TestMusicForYouUsesCachedPersonalizedFeed(t *testing.T) {
	cleanup := setupMusicPrefsTestDB(t)
	defer cleanup()

	const userID = "u_fy_1"
	token, _ := createToken(userID, "fy@test.local")

	_, err := db.DB.Exec(
		`INSERT INTO user_profiles (user_id, genres_json, artists_json) VALUES (?, ?, ?)`,
		userID, `["🔥 Фонк"]`, `["Kavinsky"]`,
	)
	if err != nil {
		t.Fatalf("seed user_profiles failed: %v", err)
	}

	queries := buildRecommendationQueries([]string{"🔥 Фонк"}, []string{"Kavinsky"}, nil)
	cacheKey := forYouCacheKey(userID, queries)
	homeFeedCacheMu.Lock()
	homeFeedCache[cacheKey] = homeFeedCacheItem{
		tracks: []models.Track{
			{ID: "fy_1", VideoID: "fy_1", Title: "Nightcall", Artist: "Kavinsky", Source: "youtube"},
		},
		expiresAt: time.Now().Add(time.Minute),
	}
	homeFeedCacheMu.Unlock()
	defer func() {
		homeFeedCacheMu.Lock()
		delete(homeFeedCache, cacheKey)
		homeFeedCacheMu.Unlock()
	}()

	streamCacheMu.Lock()
	streamCache["fy_1"] = streamCacheItem{url: "https://example.invalid/a.m4a", expiresAt: time.Now().Add(time.Minute)}
	streamCacheMu.Unlock()
	defer func() {
		streamCacheMu.Lock()
		delete(streamCache, "fy_1")
		streamCacheMu.Unlock()
	}()

	req := httptest.NewRequest(http.MethodGet, "/music/for-you?limit=10", nil)
	req.Header.Set("Authorization", "Bearer "+token)
	rec := httptest.NewRecorder()
	MusicForYouHandler(rec, req)

	if rec.Code != http.StatusOK {
		t.Fatalf("GET /music/for-you status = %d: %s", rec.Code, rec.Body.String())
	}

	var resp struct {
		Tracks       []models.Track `json:"tracks"`
		Personalized bool           `json:"personalized"`
		Queries      []string       `json:"queries"`
	}
	if err := json.NewDecoder(rec.Body).Decode(&resp); err != nil {
		t.Fatalf("decode response failed: %v", err)
	}
	if !resp.Personalized || len(resp.Tracks) != 1 || resp.Tracks[0].ID != "fy_1" {
		t.Fatalf("unexpected /music/for-you response: %+v", resp)
	}
}

func TestIsEligibleForRecommendation(t *testing.T) {
	cases := []struct {
		name  string
		track models.Track
		want  bool
	}{
		{"normal song", models.Track{Title: "Nightcall", DurationSeconds: 258}, true},
		{"unknown duration normal title", models.Track{Title: "Blinding Lights", DurationSeconds: 0}, true},
		{"hour-long mix", models.Track{Title: "Deep House Chill", DurationSeconds: 3600}, false},
		{"title 1 hour", models.Track{Title: "Phonk 1 Hour Loop", DurationSeconds: 300}, false},
		{"title dj set", models.Track{Title: "Techno DJ Set Berlin", DurationSeconds: 300}, false},
		{"title podcast", models.Track{Title: "Музыкальный подкаст #12", DurationSeconds: 240}, false},
		{"soundcloud preview flag", models.Track{Title: "Hit Track", DurationSeconds: 180, IsPreview: true}, false},
		{"30s snippet duration", models.Track{Title: "Hit Track", DurationSeconds: 30}, false},
	}
	for _, tc := range cases {
		if got := isEligibleForRecommendation(tc.track); got != tc.want {
			t.Errorf("%s: isEligibleForRecommendation() = %v, want %v", tc.name, got, tc.want)
		}
	}
}

func TestIsSoundCloudPreview(t *testing.T) {
	if !isSoundCloudPreview(30, "", "", false) {
		t.Error("expected 30s SoundCloud track to be detected as preview")
	}
	if !isSoundCloudPreview(210, "subscriber_only", "", false) {
		t.Error("expected subscriber_only to be detected as preview")
	}
	if !isSoundCloudPreview(210, "", "SNIP", false) {
		t.Error("expected SNIP policy to be detected as preview")
	}
	if isSoundCloudPreview(210, "public", "ALLOW", false) {
		t.Error("expected normal 210s public track NOT to be preview")
	}
}

func TestSanitizeStringSliceUTF8AndDedup(t *testing.T) {
	got := sanitizeStringSlice(
		[]string{"  Miyagi ", "miyagi", "🔥 Фонк", "🔥 фонк", "ОченьДлинноеНазваниеИсполнителя"},
		20,
		10,
	)
	want := []string{"Miyagi", "🔥 Фонк", "ОченьДлинн"}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("sanitizeStringSlice() = %v, want %v", got, want)
	}
}
