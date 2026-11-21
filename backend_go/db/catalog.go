package db

import (
	"encoding/json"
	"strings"
	"time"
)

type CatalogTrackRow struct {
	VideoID         string
	Title           string
	Artist          string
	ThumbnailURL    string
	DurationSeconds int
	Source          string
	HasLocal        bool
}

type SavedTrackRef struct {
	VideoID string
	Title   string
	Artist  string
}

func UpsertTrackCatalog(items []CatalogTrackRow) {
	if DB == nil || len(items) == 0 {
		return
	}
	tx, err := DB.Begin()
	if err != nil {
		return
	}
	stmt, err := tx.Prepare(`
		INSERT INTO track_catalog (video_id, title, artist, thumbnail_url, duration_seconds, source, search_text, has_local, updated_at)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
		ON CONFLICT(video_id) DO UPDATE SET
			title = CASE WHEN excluded.title != '' THEN excluded.title ELSE track_catalog.title END,
			artist = CASE WHEN excluded.artist != '' THEN excluded.artist ELSE track_catalog.artist END,
			thumbnail_url = CASE WHEN excluded.thumbnail_url != '' THEN excluded.thumbnail_url ELSE track_catalog.thumbnail_url END,
			duration_seconds = CASE WHEN excluded.duration_seconds > 0 THEN excluded.duration_seconds ELSE track_catalog.duration_seconds END,
			source = CASE WHEN excluded.source != '' THEN excluded.source ELSE track_catalog.source END,
			search_text = excluded.search_text,
			has_local = MAX(track_catalog.has_local, excluded.has_local),
			updated_at = excluded.updated_at
	`)
	if err != nil {
		_ = tx.Rollback()
		return
	}
	defer stmt.Close()

	now := time.Now().Unix()
	for _, it := range items {
		vid := strings.TrimSpace(it.VideoID)
		if vid == "" || strings.TrimSpace(it.Title) == "" {
			continue
		}
		searchText := strings.ToLower(strings.TrimSpace(it.Title + " " + it.Artist))
		hasLocal := 0
		if it.HasLocal {
			hasLocal = 1
		}
		src := strings.TrimSpace(it.Source)
		if src == "" {
			src = "youtube"
		}
		_, _ = stmt.Exec(vid, it.Title, it.Artist, it.ThumbnailURL, it.DurationSeconds, src, searchText, hasLocal, now)
	}
	_ = tx.Commit()
}

func MarkTrackLocalCached(videoID string, hasLocal bool) {
	if DB == nil || strings.TrimSpace(videoID) == "" {
		return
	}
	val := 0
	if hasLocal {
		val = 1
	}
	_, _ = DB.Exec(
		"UPDATE track_catalog SET has_local = ?, updated_at = ? WHERE video_id = ?",
		val, time.Now().Unix(), strings.TrimSpace(videoID),
	)
}

func escapeLikePattern(s string) string {
	return strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`).Replace(s)
}

func SearchLocalTrackCatalog(query, source string, limit int) []CatalogTrackRow {
	if DB == nil || strings.TrimSpace(query) == "" {
		return nil
	}
	if limit <= 0 || limit > 300 {
		limit = 50
	}

	words := strings.Fields(strings.ToLower(strings.TrimSpace(query)))
	if len(words) == 0 {
		return nil
	}

	var conds []string
	var args []interface{}
	for _, w := range words {
		if len(conds) >= 5 {
			break
		}
		conds = append(conds, "search_text LIKE ? ESCAPE '\\'")
		args = append(args, "%"+escapeLikePattern(w)+"%")
	}

	src := strings.ToLower(strings.TrimSpace(source))
	if src != "" && src != "all" {
		conds = append(conds, "source = ?")
		args = append(args, src)
	}

	args = append(args, limit)
	q := "SELECT video_id, title, artist, thumbnail_url, duration_seconds, source, has_local FROM track_catalog WHERE " +
		strings.Join(conds, " AND ") +
		" ORDER BY has_local DESC, updated_at DESC LIMIT ?"

	rows, err := DB.Query(q, args...)
	if err != nil {
		return nil
	}
	defer rows.Close()

	var out []CatalogTrackRow
	for rows.Next() {
		var r CatalogTrackRow
		var localInt int
		if err := rows.Scan(&r.VideoID, &r.Title, &r.Artist, &r.ThumbnailURL, &r.DurationSeconds, &r.Source, &localInt); err == nil {
			r.HasLocal = localInt > 0
			out = append(out, r)
		}
	}
	return out
}

func GetCatalogTrackByID(videoID string) (CatalogTrackRow, bool) {
	if DB == nil || strings.TrimSpace(videoID) == "" {
		return CatalogTrackRow{}, false
	}
	var r CatalogTrackRow
	var localInt int
	err := DB.QueryRow(
		"SELECT video_id, title, artist, thumbnail_url, duration_seconds, source, has_local FROM track_catalog WHERE video_id = ?",
		strings.TrimSpace(videoID),
	).Scan(&r.VideoID, &r.Title, &r.Artist, &r.ThumbnailURL, &r.DurationSeconds, &r.Source, &localInt)
	if err != nil {
		return CatalogTrackRow{}, false
	}
	r.HasLocal = localInt > 0
	return r, true
}

func GetCatalogStats() (totalTracks int, localTracks int) {
	if DB == nil {
		return 0, 0
	}
	_ = DB.QueryRow("SELECT COUNT(*), COALESCE(SUM(CASE WHEN has_local > 0 THEN 1 ELSE 0 END), 0) FROM track_catalog").Scan(&totalTracks, &localTracks)
	return totalTracks, localTracks
}

func GetCatalogCountsBySource() map[string]int {
	counts := make(map[string]int)
	if DB == nil {
		return counts
	}
	rows, err := DB.Query("SELECT source, COUNT(*) FROM track_catalog GROUP BY source")
	if err != nil {
		return counts
	}
	defer rows.Close()
	for rows.Next() {
		var src string
		var cnt int
		if err := rows.Scan(&src, &cnt); err == nil && src != "" {
			counts[src] = cnt
		}
	}
	return counts
}

func GetCatalogTracksBySource(source string, limit int) []CatalogTrackRow {
	if DB == nil {
		return nil
	}
	if limit <= 0 || limit > 500 {
		limit = 350
	}
	src := strings.ToLower(strings.TrimSpace(source))
	var (
		q    string
		args []interface{}
	)
	if src == "" || src == "all" || src == "mixed" {
		q = "SELECT video_id, title, artist, thumbnail_url, duration_seconds, source, has_local FROM track_catalog ORDER BY has_local DESC, updated_at DESC LIMIT ?"
		args = []interface{}{limit}
	} else {
		q = "SELECT video_id, title, artist, thumbnail_url, duration_seconds, source, has_local FROM track_catalog WHERE source = ? ORDER BY has_local DESC, updated_at DESC LIMIT ?"
		args = []interface{}{src, limit}
	}

	rows, err := DB.Query(q, args...)
	if err != nil {
		return nil
	}
	defer rows.Close()

	var out []CatalogTrackRow
	for rows.Next() {
		var r CatalogTrackRow
		var localInt int
		if err := rows.Scan(&r.VideoID, &r.Title, &r.Artist, &r.ThumbnailURL, &r.DurationSeconds, &r.Source, &localInt); err == nil {
			r.HasLocal = localInt > 0
			out = append(out, r)
		}
	}
	return out
}

func GetFeedCache(key string, allowStale bool) ([]byte, bool) {
	if DB == nil || strings.TrimSpace(key) == "" {
		return nil, false
	}
	var raw string
	var expiresAt int64
	err := DB.QueryRow("SELECT tracks_json, expires_at FROM feed_cache WHERE feed_key = ?", key).Scan(&raw, &expiresAt)
	if err != nil || raw == "" {
		return nil, false
	}
	if !allowStale && expiresAt <= time.Now().Unix() {
		return nil, false
	}
	return []byte(raw), true
}

func SetFeedCache(key string, tracksJSON []byte, ttlSeconds int64) {
	if DB == nil || strings.TrimSpace(key) == "" || len(tracksJSON) == 0 {
		return
	}
	now := time.Now().Unix()
	exp := now + ttlSeconds
	_, _ = DB.Exec(`
		INSERT INTO feed_cache (feed_key, tracks_json, expires_at, updated_at)
		VALUES (?, ?, ?, ?)
		ON CONFLICT(feed_key) DO UPDATE SET
			tracks_json = excluded.tracks_json,
			expires_at = excluded.expires_at,
			updated_at = excluded.updated_at
	`, key, string(tracksJSON), exp, now)
}

func GetSearchCache(key string) ([]byte, bool) {
	if DB == nil || strings.TrimSpace(key) == "" {
		return nil, false
	}
	var raw string
	var expiresAt int64
	err := DB.QueryRow("SELECT tracks_json, expires_at FROM search_cache WHERE cache_key = ?", key).Scan(&raw, &expiresAt)
	if err != nil || raw == "" || expiresAt <= time.Now().Unix() {
		return nil, false
	}
	return []byte(raw), true
}

func SetSearchCache(key string, tracksJSON []byte, ttlSeconds int64) {
	if DB == nil || strings.TrimSpace(key) == "" || len(tracksJSON) == 0 {
		return
	}
	exp := time.Now().Unix() + ttlSeconds
	_, _ = DB.Exec(`
		INSERT INTO search_cache (cache_key, tracks_json, expires_at)
		VALUES (?, ?, ?)
		ON CONFLICT(cache_key) DO UPDATE SET
			tracks_json = excluded.tracks_json,
			expires_at = excluded.expires_at
	`, key, string(tracksJSON), exp)
}

func GetUserSavedTrackRefs(limit int) []SavedTrackRef {
	if DB == nil {
		return nil
	}
	if limit <= 0 {
		limit = 30
	}
	seen := make(map[string]struct{})
	var out []SavedTrackRef

	collect := func(query string) {
		rows, err := DB.Query(query, limit)
		if err != nil {
			return
		}
		defer rows.Close()
		for rows.Next() {
			var rawJSON string
			if err := rows.Scan(&rawJSON); err != nil {
				continue
			}
			var m map[string]interface{}
			if err := json.Unmarshal([]byte(rawJSON), &m); err != nil {
				continue
			}
			vid, _ := m["videoId"].(string)
			if vid == "" {
				vid, _ = m["youtubeId"].(string)
			}
			if vid == "" {
				vid, _ = m["id"].(string)
			}
			vid = strings.TrimSpace(vid)
			if vid == "" {
				continue
			}
			if _, ok := seen[vid]; ok {
				continue
			}
			seen[vid] = struct{}{}
			title, _ := m["title"].(string)
			artist, _ := m["artist"].(string)
			out = append(out, SavedTrackRef{
				VideoID: vid,
				Title:   strings.TrimSpace(title),
				Artist:  strings.TrimSpace(artist),
			})
			if len(out) >= limit {
				return
			}
		}
	}

	collect("SELECT track_json FROM liked_tracks ORDER BY created_at DESC LIMIT ?")
	if len(out) < limit {
		collect("SELECT track_json FROM playlist_tracks ORDER BY added_at DESC LIMIT ?")
	}
	return out
}
