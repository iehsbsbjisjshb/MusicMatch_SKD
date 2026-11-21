package handlers

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"musicmatch-backend/models"
)

func TestNormalizeSearchSource(t *testing.T) {
	cases := map[string]string{
		"":           "all",
		"all":        "all",
		"youtube":    "youtube",
		"YouTube":    "youtube",
		"soundcloud": "soundcloud",
		"spotify":    "spotify",
		" Spotify ":  "spotify",
		"vk":         "vk",
		" VK ":       "vk",
		"unknown":    "all",
	}
	for input, want := range cases {
		if got := normalizeSearchSource(input); got != want {
			t.Errorf("normalizeSearchSource(%q) = %q, want %q", input, got, want)
		}
	}
}

func TestMusicSearchHandlerSpotifySource(t *testing.T) {
	const testID = "sp_test_vid1"
	const cacheKey = "spotify:daft punk"

	searchCacheMu.Lock()
	searchCache[cacheKey] = homeFeedCacheItem{
		tracks: []models.Track{
			{
				ID:              testID,
				VideoID:         testID,
				Title:           "One More Time",
				Artist:          "Daft Punk",
				DurationSeconds: 320,
				Source:          "spotify",
			},
		},
		expiresAt: time.Now().Add(time.Minute),
	}
	searchCacheMu.Unlock()
	defer func() {
		searchCacheMu.Lock()
		delete(searchCache, cacheKey)
		searchCacheMu.Unlock()
	}()

	streamCacheMu.Lock()
	streamCache[testID] = streamCacheItem{
		url:       "https://example.invalid/audio.m4a",
		expiresAt: time.Now().Add(time.Minute),
	}
	streamCacheMu.Unlock()
	defer func() {
		streamCacheMu.Lock()
		delete(streamCache, testID)
		streamCacheMu.Unlock()
	}()

	req := httptest.NewRequest(http.MethodGet, "/music/search?q=daft+punk&source=spotify", nil)
	rec := httptest.NewRecorder()
	MusicSearchHandler(rec, req)

	if rec.Code != http.StatusOK {
		t.Fatalf("expected status 200, got %d: %s", rec.Code, rec.Body.String())
	}

	var resp struct {
		Query   string         `json:"query"`
		Source  string         `json:"source"`
		Results []models.Track `json:"results"`
	}
	if err := json.NewDecoder(rec.Body).Decode(&resp); err != nil {
		t.Fatalf("decode response failed: %v", err)
	}
	if resp.Source != "spotify" {
		t.Fatalf("expected source spotify, got %q", resp.Source)
	}
	if len(resp.Results) != 1 || resp.Results[0].Source != "spotify" {
		t.Fatalf("expected 1 spotify track, got %+v", resp.Results)
	}
}
