package handlers

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"
	"unicode"

	"musicmatch-backend/db"
	"musicmatch-backend/models"
)

func stripLeadingDecorations(s string) string {
	s = strings.TrimSpace(s)
	runes := []rune(s)
	idx := 0
	for idx < len(runes) {
		r := runes[idx]
		if unicode.IsLetter(r) || unicode.IsDigit(r) {
			break
		}
		idx++
	}
	return strings.TrimSpace(string(runes[idx:]))
}

func splitCSVParam(raw string) []string {
	if strings.TrimSpace(raw) == "" {
		return nil
	}
	parts := strings.Split(raw, ",")
	out := make([]string, 0, len(parts))
	for _, p := range parts {
		if cleaned := sanitizeServerPayload(p); cleaned != "" {
			out = append(out, cleaned)
		}
	}
	return out
}

// buildRecommendationQueries формирует до 4 разнообразных поисковых запросов
// на основе выбранных исполнителей, жанров и недавних лайков пользователя.
func buildRecommendationQueries(genres, artists, likedArtists []string) []string {
	seen := make(map[string]struct{})
	queries := make([]string, 0, 4)

	addUnique := func(q string) {
		q = strings.TrimSpace(q)
		if q == "" || len(queries) >= 4 {
			return
		}
		key := strings.ToLower(q)
		if _, ok := seen[key]; ok {
			return
		}
		seen[key] = struct{}{}
		queries = append(queries, q)
	}

	for i, a := range artists {
		if i >= 2 {
			break
		}
		addUnique(a)
	}
	for i, g := range genres {
		if i >= 2 {
			break
		}
		clean := stripLeadingDecorations(g)
		if clean == "" {
			continue
		}
		addUnique(clean + " музыка")
	}
	for _, a := range likedArtists {
		if strings.EqualFold(a, "Unknown") || strings.EqualFold(a, "Unknown Artist") {
			continue
		}
		addUnique(a)
	}
	return queries
}

func invalidateUserForYouCache(userID string) {
	if userID == "" {
		return
	}
	prefix := "foryou:" + userID + ":"
	homeFeedCacheMu.Lock()
	for k := range homeFeedCache {
		if strings.HasPrefix(k, prefix) {
			delete(homeFeedCache, k)
		}
	}
	homeFeedCacheMu.Unlock()
}

// GET / POST /music/preferences — получение или сохранение музыкальных предпочтений пользователя
func MusicPreferencesHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	callerID := extractBearerUserID(r)
	if callerID == "" {
		sendJSONError(w, "Требуется авторизация", http.StatusUnauthorized)
		return
	}

	if r.Method == http.MethodGet {
		prof := loadUserMusicProfile(callerID)
		if prof.Genres == nil {
			prof.Genres = []string{}
		}
		if prof.Artists == nil {
			prof.Artists = []string{}
		}
		json.NewEncoder(w).Encode(map[string]interface{}{
			"genres":          prof.Genres,
			"artists":         prof.Artists,
			"has_preferences": len(prof.Genres) > 0 || len(prof.Artists) > 0,
		})
		return
	}

	if r.Method != http.MethodPost && r.Method != http.MethodPut {
		sendJSONError(w, "Метод не поддерживается", http.StatusMethodNotAllowed)
		return
	}

	var req struct {
		Genres  []string `json:"genres"`
		Artists []string `json:"artists"`
	}
	if err := decodeJSONLimited(w, r, &req, 32*1024); err != nil {
		sendJSONError(w, "Неверный JSON", http.StatusBadRequest)
		return
	}

	genres := sanitizeStringSlice(req.Genres, 20, 80)
	artists := sanitizeStringSlice(req.Artists, 20, 80)
	genresBytes, _ := json.Marshal(genres)
	artistsBytes, _ := json.Marshal(artists)

	if db.DB != nil {
		prof := loadUserMusicProfile(callerID)
		tracksBytes, _ := json.Marshal(prof.Tracks)
		photosBytes, _ := json.Marshal(prof.Photos)
		_, err := db.DB.Exec(`
			INSERT INTO user_profiles (user_id, age, city, bio, avatar_url, gender, target_gender, goal, photos_json, genres_json, artists_json, tracks_json, is_active, updated_at)
			VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, CURRENT_TIMESTAMP)
			ON CONFLICT(user_id) DO UPDATE SET
				genres_json = excluded.genres_json,
				artists_json = excluded.artists_json,
				updated_at = CURRENT_TIMESTAMP
		`, callerID, prof.Age, prof.City, prof.Bio, prof.AvatarURL, prof.Gender, prof.TargetGender, prof.Goal,
			string(photosBytes), string(genresBytes), string(artistsBytes), string(tracksBytes))
		if err != nil {
			sendJSONError(w, "Ошибка сохранения предпочтений", http.StatusInternalServerError)
			return
		}
	}

	invalidateUserForYouCache(callerID)

	json.NewEncoder(w).Encode(map[string]interface{}{
		"status":          "ok",
		"genres":          genres,
		"artists":         artists,
		"has_preferences": len(genres) > 0 || len(artists) > 0,
	})
}

func loadRecentLikedArtists(userID string, limit int) []string {
	if db.DB == nil || userID == "" {
		return nil
	}
	rows, err := db.DB.Query(
		`SELECT track_json FROM liked_tracks WHERE user_id = ? ORDER BY created_at DESC LIMIT ?`,
		userID, limit,
	)
	if err != nil {
		return nil
	}
	defer rows.Close()

	var artists []string
	for rows.Next() {
		var raw string
		if err := rows.Scan(&raw); err != nil {
			continue
		}
		var t models.Track
		if err := json.Unmarshal([]byte(raw), &t); err == nil && strings.TrimSpace(t.Artist) != "" {
			artists = append(artists, strings.TrimSpace(t.Artist))
		}
	}
	return artists
}

const (
	recMinDurationSec = 45  // отсекаем 30с превью и короткие джинглы из ленты рекомендаций
	recMaxDurationSec = 600 // отсекаем часовые DJ-миксы, подкасты и полные альбомы (> 10 мин)
)

var recBlockedTitleKeywords = []string{
	"1 hour", "2 hour", "3 hour", "10 hour",
	"1 час", "2 часа", "3 часа",
	"full album", "полный альбом",
	"dj set", "live set", "boiler room",
	"podcast", "подкаст", "interview", "интервью",
	"reaction", "реакция",
	"megamix", "мегамикс", "сборник", "compilation",
	"nonstop", "non-stop", "playlist", "плейлист",
}

// isEligibleForRecommendation фильтрует длинные миксы, подкасты и 30с превью из ленты «Для вас».
func isEligibleForRecommendation(t models.Track) bool {
	if t.IsPreview {
		return false
	}
	if t.DurationSeconds > recMaxDurationSec {
		return false
	}
	if t.DurationSeconds > 0 && t.DurationSeconds < recMinDurationSec {
		return false
	}
	lowerTitle := strings.ToLower(strings.TrimSpace(t.Title))
	for _, kw := range recBlockedTitleKeywords {
		if strings.Contains(lowerTitle, kw) {
			return false
		}
	}
	return true
}

func forYouCacheKey(userID string, queries []string) string {
	h := sha256.Sum256([]byte(strings.Join(queries, "|")))
	return "foryou:" + userID + ":" + hex.EncodeToString(h[:8])
}

// GET /music/for-you?limit=20&genres=...&artists=...
func MusicForYouHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	if r.Method != http.MethodGet {
		sendJSONError(w, "Метод не поддерживается", http.StatusMethodNotAllowed)
		return
	}

	limit := 20
	if l := r.URL.Query().Get("limit"); l != "" {
		if val, err := strconv.Atoi(l); err == nil && val > 0 && val <= 50 {
			limit = val
		}
	}

	callerID := extractBearerUserID(r)
	var genres, artists, likedArtists []string
	if callerID != "" {
		prof := loadUserMusicProfile(callerID)
		genres = prof.Genres
		artists = prof.Artists
		likedArtists = loadRecentLikedArtists(callerID, 10)
	}
	if len(genres) == 0 {
		genres = splitCSVParam(r.URL.Query().Get("genres"))
	}
	if len(artists) == 0 {
		artists = splitCSVParam(r.URL.Query().Get("artists"))
	}

	queries := buildRecommendationQueries(genres, artists, likedArtists)
	if len(queries) == 0 {
		tracks, err := getMixedRecommendations(limit)
		if err != nil || len(tracks) == 0 {
			tracks = getFallbackFeedTracks("all", limit)
		}
		json.NewEncoder(w).Encode(map[string]interface{}{
			"tracks":       tracks,
			"personalized": false,
			"queries":      []string{},
		})
		return
	}

	cacheKey := forYouCacheKey(callerID, queries)
	if cached, ok := getCachedHomeFeed(cacheKey, limit); ok {
		json.NewEncoder(w).Encode(map[string]interface{}{
			"tracks":       cached,
			"personalized": true,
			"queries":      queries,
		})
		return
	}

	// Параллельно ищем треки по каждому предпочтению и перемешиваем с дедупликацией
	buckets := make([][]models.Track, len(queries))
	var wg sync.WaitGroup
	for i, q := range queries {
		wg.Add(1)
		go func(idx int, query string) {
			defer wg.Done()
			if tracks, err := searchMusicWithSource(query, "all", 12); err == nil {
				filtered := make([]models.Track, 0, len(tracks))
				for _, t := range tracks {
					if isEligibleForRecommendation(t) {
						filtered = append(filtered, t)
					}
				}
				buckets[idx] = filtered
			}
		}(i, q)
	}
	wg.Wait()

	seenIDs := make(map[string]struct{})
	combined := make([]models.Track, 0, limit)
	maxBucketLen := 0
	for _, b := range buckets {
		if len(b) > maxBucketLen {
			maxBucketLen = len(b)
		}
	}
	for row := 0; row < maxBucketLen && len(combined) < limit; row++ {
		for col := range buckets {
			if row >= len(buckets[col]) {
				continue
			}
			t := buckets[col][row]
			idKey := strings.TrimSpace(t.ID)
			if idKey == "" {
				idKey = strings.TrimSpace(t.VideoID)
			}
			if idKey == "" {
				continue
			}
			if _, exists := seenIDs[idKey]; exists {
				continue
			}
			seenIDs[idKey] = struct{}{}
			combined = append(combined, t)
			if len(combined) >= limit {
				break
			}
		}
	}

	if len(combined) == 0 {
		var err error
		combined, err = getMixedRecommendations(limit)
		if err != nil || len(combined) == 0 {
			combined = getFallbackFeedTracks("all", limit)
		}
	} else {
		homeFeedCacheMu.Lock()
		homeFeedCache[cacheKey] = homeFeedCacheItem{
			tracks:    combined,
			expiresAt: time.Now().Add(15 * time.Minute),
		}
		homeFeedCacheMu.Unlock()
		PrewarmTracks(combined, 4)
	}

	json.NewEncoder(w).Encode(map[string]interface{}{
		"tracks":       sliceLimitTracks(combined, limit),
		"personalized": true,
		"queries":      queries,
	})
}
