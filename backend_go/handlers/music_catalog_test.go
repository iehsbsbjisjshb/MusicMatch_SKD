package handlers

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
	"time"

	"musicmatch-backend/db"
	"musicmatch-backend/models"
)

func TestPersistentFeedAndSearchAndCatalogCache(t *testing.T) {
	tmpDir := t.TempDir()
	dbPath := filepath.Join(tmpDir, "test_catalog.db")
	oldDBEnv := os.Getenv("DB_PATH")
	_ = os.Setenv("DB_PATH", dbPath)
	defer func() {
		if oldDBEnv == "" {
			_ = os.Unsetenv("DB_PATH")
		} else {
			_ = os.Setenv("DB_PATH", oldDBEnv)
		}
	}()

	if err := db.InitDB(dbPath); err != nil {
		t.Fatalf("InitDB failed: %v", err)
	}
	defer func() {
		if db.DB != nil {
			_ = db.DB.Close()
		}
	}()

	if gotDir := getAudioCacheDir(); gotDir != filepath.Join(tmpDir, "audio_cache") {
		t.Fatalf("unexpected getAudioCacheDir: got %q", gotDir)
	}

	// Verify persistent feed_cache & track_catalog
	sample := []models.Track{
		{
			ID:              "cat_vid_1",
			VideoID:         "cat_vid_1",
			Title:           "Midnight City",
			Artist:          "M83",
			DurationSeconds: 243,
			Source:          "youtube",
		},
		{
			ID:              "cat_vid_2",
			VideoID:         "cat_vid_2",
			Title:           "Струна",
			Artist:          "Юта",
			DurationSeconds: 160,
			Source:          "vk",
		},
	}

	rawJSON, _ := json.Marshal(sample)
	db.SetFeedCache("vk", rawJSON, 3600)
	db.UpsertTrackCatalog(tracksToCatalogRows(sample))
	db.MarkTrackLocalCached("cat_vid_2", true)

	// Clear RAM feed cache and ensure getCachedHomeFeed restores from SQLite
	homeFeedCacheMu.Lock()
	delete(homeFeedCache, "vk")
	homeFeedCacheMu.Unlock()

	restored, ok := getCachedHomeFeed("vk", 10)
	if !ok || len(restored) != 2 || restored[1].Title != "Струна" {
		t.Fatalf("expected SQLite feed restore, got ok=%v len=%d", ok, len(restored))
	}

	// Verify local catalog search prioritizes locally cached tracks
	localHits := db.SearchLocalTrackCatalog("Юта Струна", "all", 10)
	if len(localHits) != 1 || localHits[0].VideoID != "cat_vid_2" || !localHits[0].HasLocal {
		t.Fatalf("unexpected local catalog search result: %+v", localHits)
	}

	// Verify MusicCacheStatsHandler reports catalog + audio_cache stats cleanly
	cacheDir := getAudioCacheDir()
	_ = os.MkdirAll(cacheDir, 0755)
	_ = os.WriteFile(filepath.Join(cacheDir, "cat_vid_2.m4a"), make([]byte, 20480), 0644)

	req := httptest.NewRequest(http.MethodGet, "/music/cache-stats", nil)
	rec := httptest.NewRecorder()
	MusicCacheStatsHandler(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200 OK, got %d", rec.Code)
	}
	var stats struct {
		CatalogTracks   int `json:"catalog_tracks"`
		CatalogCached   int `json:"catalog_cached"`
		AudioCacheFiles int `json:"audio_cache_files"`
	}
	if err := json.NewDecoder(rec.Body).Decode(&stats); err != nil {
		t.Fatalf("decode stats failed: %v", err)
	}
	if stats.CatalogTracks != 2 || stats.CatalogCached != 1 || stats.AudioCacheFiles != 1 {
		t.Fatalf("unexpected cache stats: %+v", stats)
	}

	// Verify stale tmp cleanup
	staleTmp := filepath.Join(cacheDir, "tmp_old_1.raw")
	_ = os.WriteFile(staleTmp, []byte("junk"), 0644)
	oldTime := time.Now().Add(-30 * time.Minute)
	_ = os.Chtimes(staleTmp, oldTime, oldTime)
	cleanupOldAudioCache()
	if _, err := os.Stat(staleTmp); !os.IsNotExist(err) {
		t.Fatalf("expected stale tmp file to be removed")
	}
}
