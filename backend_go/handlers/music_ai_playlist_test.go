package handlers

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"musicmatch-backend/models"
)

func TestParseAIPlaylistPlan(t *testing.T) {
	raw := "```json\n{\"title\":\"Ночной неон\",\"description\":\"Атмосферный синтвейв для поездки\",\"queries\":[\"Kavinsky - Nightcall\",\"Kavinsky - Nightcall\",\"The Midnight - Sunset\"]}\n```"
	plan, ok := parseAIPlaylistPlan(raw)
	if !ok {
		t.Fatalf("expected valid plan parse")
	}
	if plan.Title != "Ночной неон" {
		t.Fatalf("unexpected title: %q", plan.Title)
	}
	if len(plan.Queries) != 2 {
		t.Fatalf("expected 2 deduplicated queries, got %v", plan.Queries)
	}
}

func TestMusicAIPlaylistQuotaAndFallback(t *testing.T) {
	cleanup := setupMusicPrefsTestDB(t)
	defer cleanup()

	// Сбрасываем квоты и ключи ИИ для детерминированного теста
	aiPlaylistQuotaMu.Lock()
	aiPlaylistQuotas = make(map[string]*aiPlaylistQuota)
	aiPlaylistQuotaMu.Unlock()

	t.Setenv("GROQ_API_KEY", "")
	t.Setenv("GEMINI_API_KEY", "")
	t.Setenv("OPENROUTER_API_KEY", "")

	origSearch := aiPlaylistSearchFn
	aiPlaylistSearchFn = func(query, source string, limit int) ([]models.Track, error) {
		return []models.Track{
			{
				ID:              "ai_" + strings.ReplaceAll(query, " ", "_"),
				VideoID:         "ai_" + strings.ReplaceAll(query, " ", "_"),
				Title:           "Track for " + query,
				Artist:          "Artist " + query,
				DurationSeconds: 210,
				Source:          "youtube",
			},
			{
				ID:              "preview_skip",
				VideoID:         "preview_skip",
				Title:           "Preview Track",
				Artist:          "SkipMe",
				DurationSeconds: 30,
				IsPreview:       true,
			},
		}, nil
	}
	defer func() { aiPlaylistSearchFn = origSearch }()

	token, _ := createToken("u_ai_pl_1", "ai@test.local")

	// Unauthorized -> 401
	rec401 := httptest.NewRecorder()
	MusicAIPlaylistHandler(rec401, httptest.NewRequest(http.MethodPost, "/music/ai-playlist", strings.NewReader(`{"prompt":"ночная поездка"}`)))
	if rec401.Code != http.StatusUnauthorized {
		t.Fatalf("expected 401, got %d", rec401.Code)
	}

	// Valid POST -> 200, tracks filtered (no 30s preview), remaining_today = 9
	req := httptest.NewRequest(http.MethodPost, "/music/ai-playlist", strings.NewReader(`{"prompt":"ночная поездка","count":8,"use_tastes":false}`))
	req.Header.Set("Authorization", "Bearer "+token)
	rec := httptest.NewRecorder()
	MusicAIPlaylistHandler(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d: %s", rec.Code, rec.Body.String())
	}
	var resp struct {
		Title          string         `json:"title"`
		Description    string         `json:"description"`
		Tracks         []models.Track `json:"tracks"`
		RemainingToday int            `json:"remaining_today"`
	}
	if err := json.NewDecoder(rec.Body).Decode(&resp); err != nil {
		t.Fatalf("decode failed: %v", err)
	}
	if len(resp.Tracks) == 0 {
		t.Fatalf("expected non-empty tracks")
	}
	for _, tr := range resp.Tracks {
		if tr.IsPreview {
			t.Fatalf("preview track leaked into AI playlist: %+v", tr)
		}
	}
	if resp.RemainingToday != aiPlaylistDailyLimit-1 {
		t.Fatalf("expected remaining_today=%d, got %d", aiPlaylistDailyLimit-1, resp.RemainingToday)
	}

	// Quota exhaustion -> 429
	now := time.Now()
	for i := 0; i < aiPlaylistDailyLimit-1; i++ {
		consumeAIPlaylistQuota("u_ai_pl_1", now)
	}
	req429 := httptest.NewRequest(http.MethodPost, "/music/ai-playlist", strings.NewReader(`{"prompt":"фонк"}`))
	req429.Header.Set("Authorization", "Bearer "+token)
	rec429 := httptest.NewRecorder()
	MusicAIPlaylistHandler(rec429, req429)
	if rec429.Code != http.StatusTooManyRequests {
		t.Fatalf("expected 429 on quota exhausted, got %d", rec429.Code)
	}
}

func TestAIPlaylistAnimeFilter(t *testing.T) {
	if promptRequestsAnime("ШГШ") {
		t.Fatalf("expected 'ШГШ' NOT to request anime")
	}
	if !promptRequestsAnime("крутые аниме опенинги") {
		t.Fatalf("expected 'крутые аниме опенинги' to request anime")
	}
	animeTrack := models.Track{Title: "Zankyosanka • Demon Slayer OP", Source: "anime"}
	normalTrack := models.Track{Title: "Ночной город", Source: "youtube"}
	if !isUnwantedAnimeTrack(animeTrack) {
		t.Fatalf("expected anime track to be flagged as unwanted for non-anime prompts")
	}
	if isUnwantedAnimeTrack(normalTrack) {
		t.Fatalf("expected normal track NOT to be flagged as anime")
	}
}

func TestExtractRequestedTrackCount(t *testing.T) {
	cases := []struct {
		prompt string
		want   int
	}{
		{"ШГШ. Дай мне плейлист из 5 треков", 5},
		{"Дай 2 любых трека", 2},
		{"Дай 3 случайных классных песни", 3},
		{"give me 2 random tracks", 2},
		{"3 песни для утра", 3},
		{"собери 12 треков фонка", 12},
		{"give me 7 tracks chill", 7},
		{"ночная поездка", 0},
		{"99 треков", aiPlaylistMaxTracks},
	}
	for _, tc := range cases {
		if got := extractRequestedTrackCount(tc.prompt); got != tc.want {
			t.Errorf("extractRequestedTrackCount(%q) = %d, want %d", tc.prompt, got, tc.want)
		}
	}

	if got := normalizeTrackTitleForDedup("Get Lucky (Radio Edit - feat. Pharrell Williams and Nile Rodgers)", "Daft Punk"); got != "get lucky" {
		t.Errorf("unexpected normalized title: %q", got)
	}
	if got := normalizeTrackTitleForDedup("Get Lucky [Original Version] - Daft Punk", "Daft Punk"); got != "get lucky" {
		t.Errorf("unexpected normalized title with artist suffix: %q", got)
	}

	if shouldRunDirectEntitySearch("Дай плелийст из амбишент музики сборник 50 треков") {
		t.Errorf("expected conversational prompt NOT to trigger direct entity search")
	}
	if !shouldRunDirectEntitySearch("ШГШ") {
		t.Errorf("expected short band name 'ШГШ' to trigger direct entity search")
	}
	fb := buildFallbackAIPlaylistPlan("Абишент музыка плейлист из 30 треков", nil)
	if fb.Title != "Атмосферный Ambient" || len(fb.Queries) < 12 {
		t.Fatalf("expected curated ambient fallback, got %+v", fb)
	}
	if stripped := stripFallbackNoiseWords("Дай мне плейлист из 10 треков джаз"); stripped != "джаз" {
		t.Fatalf("expected Cyrillic noise stripped to 'джаз', got %q", stripped)
	}
}
