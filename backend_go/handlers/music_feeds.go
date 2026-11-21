package handlers

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"os"
	"strconv"
	"strings"
	"sync"
	"time"

	"musicmatch-backend/db"
	"musicmatch-backend/models"
)

// Топ-хиты Spotify (мировые вирусные треки с тегом spotify)
func getSpotifyTopHits(limit int) ([]models.Track, error) {
	return fetchHomeFeedSingleflight("spotify", limit, func() ([]models.Track, error) {
		tracks, err := searchYouTubeMusic("Spotify Top Hits", 20)
		if err != nil || len(tracks) == 0 {
			tracks, err = searchYouTubeFallback("Spotify Top Hits", 20)
		}
		if err != nil || len(tracks) == 0 {
			return nil, fmt.Errorf("spotify feed unavailable")
		}
		for i := range tracks {
			tracks[i].Source = "spotify"
		}
		return tracks, nil
	})
}

// Вирусные треки SoundCloud (фонк, ремиксы, эксклюзивы)
func getSoundCloudViral(limit int) ([]models.Track, error) {
	return fetchHomeFeedSingleflight("soundcloud", limit, func() ([]models.Track, error) {
		tracks, err := searchSoundCloud("phonk viral remix", 12)
		if err != nil || len(tracks) == 0 {
			tracks, err = searchSoundCloud("top hits", 12)
		}
		if err != nil || len(tracks) == 0 {
			return nil, fmt.Errorf("soundcloud feed unavailable")
		}
		return tracks, nil
	})
}

// Чарты YouTube Music
func getYouTubeTopCharts(limit int) ([]models.Track, error) {
	return fetchHomeFeedSingleflight("youtube", limit, func() ([]models.Track, error) {
		tracks, err := searchYouTubeMusic("топ чарт хиты", 20)
		if err != nil || len(tracks) == 0 {
			tracks, err = searchYouTubeFallback("мировые хиты чарт", 20)
		}
		if err != nil || len(tracks) == 0 {
			return nil, fmt.Errorf("youtube feed unavailable")
		}
		for i := range tracks {
			tracks[i].Source = "youtube"
		}
		return tracks, nil
	})
}

// Смешанные рекомендации из разных стримингов (VK + Spotify + SoundCloud + YouTube Music)
func getMixedRecommendations(limit int) ([]models.Track, error) {
	return fetchHomeFeedSingleflight("mixed", limit, func() ([]models.Track, error) {
		var (
			vkTracks []models.Track
			spTracks []models.Track
			scTracks []models.Track
			ytTracks []models.Track
			wg       sync.WaitGroup
		)

		wg.Add(4)
		go func() {
			defer wg.Done()
			if t, err := getVKTopHits(10); err == nil {
				vkTracks = t
			}
		}()
		go func() {
			defer wg.Done()
			if t, err := getSpotifyTopHits(10); err == nil {
				spTracks = t
			}
		}()
		go func() {
			defer wg.Done()
			if t, err := getSoundCloudViral(10); err == nil {
				scTracks = t
			}
		}()
		go func() {
			defer wg.Done()
			if t, err := getYouTubeTopCharts(10); err == nil {
				ytTracks = t
			}
		}()
		wg.Wait()

		maxLen := len(vkTracks)
		if len(spTracks) > maxLen {
			maxLen = len(spTracks)
		}
		if len(scTracks) > maxLen {
			maxLen = len(scTracks)
		}
		if len(ytTracks) > maxLen {
			maxLen = len(ytTracks)
		}

		var combined []models.Track
		for i := 0; i < maxLen; i++ {
			if i < len(vkTracks) {
				combined = append(combined, vkTracks[i])
			}
			if i < len(spTracks) {
				combined = append(combined, spTracks[i])
			}
			if i < len(scTracks) {
				combined = append(combined, scTracks[i])
			}
			if i < len(ytTracks) {
				combined = append(combined, ytTracks[i])
			}
		}

		if len(combined) == 0 {
			return nil, fmt.Errorf("не удалось загрузить смешанные рекомендации")
		}
		return combined, nil
	})
}

func loadFeedBySource(src string, limit int) ([]models.Track, error) {
	switch src {
	case "vk":
		return getVKTopHits(limit)
	case "spotify":
		return getSpotifyTopHits(limit)
	case "soundcloud":
		return getSoundCloudViral(limit)
	case "youtube":
		return getYouTubeTopCharts(limit)
	case "anime":
		return getAnimeOpeningsFeed(limit)
	default:
		return getMixedRecommendations(limit)
	}
}

// GET /music/recommendations?source=all|spotify|soundcloud|youtube&limit=24
func MusicRecommendationsHandler(w http.ResponseWriter, r *http.Request) {
	src := r.URL.Query().Get("source")
	limit := 24
	if l := r.URL.Query().Get("limit"); l != "" {
		if val, err := strconv.Atoi(l); err == nil && val > 0 && val <= 50 {
			limit = val
		}
	}

	tracks, err := loadFeedBySource(src, limit)
	if err != nil || len(tracks) == 0 {
		tracks = getFallbackFeedTracks(src, limit)
	} else {
		PrewarmTracks(tracks, 4)
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]interface{}{
		"source": src,
		"tracks": tracks,
	})
}

// GET /music/trending?source=all|spotify|soundcloud|youtube&limit=15
func MusicTrendingHandler(w http.ResponseWriter, r *http.Request) {
	src := r.URL.Query().Get("source")
	limit := 15
	if l := r.URL.Query().Get("limit"); l != "" {
		if val, err := strconv.Atoi(l); err == nil && val > 0 && val <= 50 {
			limit = val
		}
	}

	tracks, err := loadFeedBySource(src, limit)
	if err != nil || len(tracks) == 0 {
		tracks = getFallbackFeedTracks(src, limit)
	} else {
		PrewarmTracks(tracks, 4)
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]interface{}{
		"source": src,
		"tracks": tracks,
	})
}

// GET /music/soundcloud-viral
func MusicSoundCloudViralHandler(w http.ResponseWriter, r *http.Request) {
	tracks, err := getSoundCloudViral(15)
	if err != nil {
		tracks = []models.Track{}
	}
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]interface{}{
		"tracks": tracks,
	})
}

// GET /music/vk-hits -> in music_vk.go
// GET /music/cache-stats
func MusicCacheStatsHandler(w http.ResponseWriter, r *http.Request) {
	catalogTotal, catalogLocal := db.GetCatalogStats()
	cacheDir := getAudioCacheDir()
	var fileCount int
	var totalBytes int64
	if entries, err := os.ReadDir(cacheDir); err == nil {
		for _, e := range entries {
			if e.IsDir() || !strings.HasSuffix(e.Name(), ".m4a") {
				continue
			}
			if info, err := e.Info(); err == nil {
				fileCount++
				totalBytes += info.Size()
			}
		}
	}
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]interface{}{
		"catalog_tracks":    catalogTotal,
		"catalog_cached":    catalogLocal,
		"audio_cache_files": fileCount,
		"audio_cache_mb":    float64(totalBytes) / (1024 * 1024),
		"audio_cache_dir":   cacheDir,
	})
}

// GET /music/spotify-hits
func MusicSpotifyHitsHandler(w http.ResponseWriter, r *http.Request) {
	tracks, err := getSpotifyTopHits(15)
	if err != nil {
		tracks = []models.Track{}
	}
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]interface{}{
		"tracks": tracks,
	})
}

// GET /music/metadata
func MusicMetadataHandler(w http.ResponseWriter, r *http.Request) {
	artist := sanitizeServerPayload(r.URL.Query().Get("artist"))
	title := sanitizeServerPayload(r.URL.Query().Get("title"))
	if len(artist) > 120 {
		artist = artist[:120]
	}
	if len(title) > 120 {
		title = title[:120]
	}

	if artist == "" || title == "" {
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(map[string]interface{}{"found": false})
		return
	}

	apiURL := fmt.Sprintf(
		"https://musicbrainz.org/ws/2/recording?query=artist:%s+AND+recording:%s&fmt=json&limit=1",
		url.QueryEscape(artist),
		url.QueryEscape(title),
	)

	req, _ := http.NewRequest(http.MethodGet, apiURL, nil)
	req.Header.Set("User-Agent", "MusicMatch/1.0 (contact@musicmatch.app)")

	client := &http.Client{Timeout: 5 * time.Second}
	resp, err := client.Do(req)
	if err != nil || resp.StatusCode != http.StatusOK {
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(map[string]interface{}{"found": false})
		return
	}
	defer resp.Body.Close()

	var mbData struct {
		Recordings []struct {
			ID           string `json:"id"`
			Title        string `json:"title"`
			ArtistCredit []struct {
				Artist struct {
					Name string `json:"name"`
				} `json:"artist"`
			} `json:"artist-credit"`
			Releases []struct {
				Title string `json:"title"`
				Date  string `json:"date"`
			} `json:"releases"`
			Tags []struct {
				Name  string `json:"name"`
				Count int    `json:"count"`
			} `json:"tags"`
		} `json:"recordings"`
	}

	if err := json.NewDecoder(resp.Body).Decode(&mbData); err != nil || len(mbData.Recordings) == 0 {
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(map[string]interface{}{"found": false})
		return
	}

	rec := mbData.Recordings[0]
	year := ""
	release := ""
	if len(rec.Releases) > 0 {
		release = rec.Releases[0].Title
		if len(rec.Releases[0].Date) >= 4 {
			year = rec.Releases[0].Date[:4]
		}
	}

	var genres []string
	for _, t := range rec.Tags {
		if t.Count > 0 {
			genres = append(genres, t.Name)
		}
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]interface{}{
		"found":   true,
		"mbid":    rec.ID,
		"title":   rec.Title,
		"artist":  artist,
		"release": release,
		"year":    year,
		"genres":  genres,
	})
}

// POST /music/like — поставить/снять лайк треку (JWT обязателен)
func MusicLikeHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	if r.Method != http.MethodPost {
		sendJSONError(w, "Метод не поддерживается", http.StatusMethodNotAllowed)
		return
	}

	callerID := extractBearerUserID(r)
	if callerID == "" {
		sendJSONError(w, "Требуется авторизация", http.StatusUnauthorized)
		return
	}
	if db.DB == nil {
		sendJSONError(w, "База данных недоступна", http.StatusInternalServerError)
		return
	}

	var req struct {
		Track   models.Track `json:"track"`
		TrackID string       `json:"track_id,omitempty"`
		Liked   *bool        `json:"liked,omitempty"`
	}
	if err := decodeJSONLimited(w, r, &req, 32*1024); err != nil {
		sendJSONError(w, "Неверный JSON", http.StatusBadRequest)
		return
	}

	track := req.Track
	trackID := strings.TrimSpace(track.ID)
	if trackID == "" {
		trackID = strings.TrimSpace(track.VideoID)
	}
	if trackID == "" {
		trackID = strings.TrimSpace(req.TrackID)
	}
	if trackID == "" || len(trackID) > 128 {
		sendJSONError(w, "Некорректный ID трека", http.StatusBadRequest)
		return
	}

	track.ID = trackID
	if strings.TrimSpace(track.VideoID) == "" {
		track.VideoID = trackID
	}
	track.Title = sanitizeServerPayload(track.Title)
	if len(track.Title) > 200 {
		track.Title = track.Title[:200]
	}
	track.Artist = sanitizeServerPayload(track.Artist)
	if len(track.Artist) > 200 {
		track.Artist = track.Artist[:200]
	}
	if track.Source == "" {
		if strings.HasPrefix(trackID, "sc_") {
			track.Source = "soundcloud"
		} else {
			track.Source = "youtube"
		}
	}

	var exists int
	_ = db.DB.QueryRow(`SELECT COUNT(*) FROM liked_tracks WHERE user_id = ? AND track_id = ?`, callerID, trackID).Scan(&exists)

	targetLiked := exists == 0
	if req.Liked != nil {
		targetLiked = *req.Liked
	}

	if targetLiked {
		if track.Title == "" {
			track.Title = "Unknown Track"
		}
		if track.Artist == "" {
			track.Artist = "Unknown Artist"
		}
		rawBytes, err := json.Marshal(track)
		if err != nil {
			sendJSONError(w, "Ошибка сериализации трека", http.StatusInternalServerError)
			return
		}
		_, err = db.DB.Exec(
			`INSERT INTO liked_tracks (user_id, track_id, track_json, created_at)
			 VALUES (?, ?, ?, CURRENT_TIMESTAMP)
			 ON CONFLICT(user_id, track_id) DO UPDATE SET track_json=excluded.track_json, created_at=CURRENT_TIMESTAMP`,
			callerID, trackID, string(rawBytes),
		)
		if err != nil {
			sendJSONError(w, "Ошибка сохранения лайка", http.StatusInternalServerError)
			return
		}
	} else {
		if _, err := db.DB.Exec(`DELETE FROM liked_tracks WHERE user_id = ? AND track_id = ?`, callerID, trackID); err != nil {
			sendJSONError(w, "Ошибка удаления лайка", http.StatusInternalServerError)
			return
		}
	}

	json.NewEncoder(w).Encode(map[string]interface{}{
		"liked":    targetLiked,
		"track_id": trackID,
	})
}

// GET /music/likes — список понравившихся треков текущего пользователя
func MusicLikesHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	if r.Method != http.MethodGet {
		sendJSONError(w, "Метод не поддерживается", http.StatusMethodNotAllowed)
		return
	}

	callerID := extractBearerUserID(r)
	if callerID == "" {
		sendJSONError(w, "Требуется авторизация", http.StatusUnauthorized)
		return
	}
	if db.DB == nil {
		sendJSONError(w, "База данных недоступна", http.StatusInternalServerError)
		return
	}

	rows, err := db.DB.Query(`SELECT track_json FROM liked_tracks WHERE user_id = ? ORDER BY created_at DESC LIMIT 200`, callerID)
	if err != nil {
		sendJSONError(w, "Ошибка чтения лайков", http.StatusInternalServerError)
		return
	}
	defer rows.Close()

	tracks := make([]models.Track, 0)
	for rows.Next() {
		var raw string
		if err := rows.Scan(&raw); err != nil {
			continue
		}
		var t models.Track
		if err := json.Unmarshal([]byte(raw), &t); err == nil && t.ID != "" {
			tracks = append(tracks, t)
		}
	}

	json.NewEncoder(w).Encode(map[string]interface{}{
		"tracks": tracks,
	})
}
