package handlers

import (
	"encoding/json"
	"net/http"
	"strconv"
	"strings"

	"musicmatch-backend/models"
)

// filterRadioTracks отбирает подходящие похожие треки без дубликатов и уже прослушанных ID.
func filterRadioTracks(candidates []models.Track, exclude map[string]struct{}, limit int) []models.Track {
	if limit <= 0 {
		limit = 6
	}
	seen := make(map[string]struct{}, len(exclude)+limit)
	for k := range exclude {
		seen[k] = struct{}{}
	}
	out := make([]models.Track, 0, limit)
	for _, t := range candidates {
		if !isEligibleForRecommendation(t) {
			continue
		}
		key := strings.TrimSpace(t.ID)
		if key == "" {
			key = strings.TrimSpace(t.VideoID)
		}
		if key == "" {
			continue
		}
		if _, dup := seen[key]; dup {
			continue
		}
		seen[key] = struct{}{}
		out = append(out, t)
		if len(out) >= limit {
			break
		}
	}
	return out
}

// GET /music/radio?artist=...&title=...&exclude=id1,id2&limit=6
// Подбирает похожие треки для бесконечного автопродолжения очереди («Радио по треку»).
func MusicRadioHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	if r.Method != http.MethodGet {
		sendJSONError(w, "Метод не поддерживается", http.StatusMethodNotAllowed)
		return
	}

	limit := 6
	if l := strings.TrimSpace(r.URL.Query().Get("limit")); l != "" {
		if v, err := strconv.Atoi(l); err == nil && v > 0 && v <= 20 {
			limit = v
		}
	}

	rawArtist := strings.TrimSpace(r.URL.Query().Get("artist"))
	rawTitle := strings.TrimSpace(r.URL.Query().Get("title"))
	cleanTitle, cleanArtist := splitCombinedTitleArtist(rawTitle, rawArtist)

	excludeSet := make(map[string]struct{})
	for _, id := range splitCSVParam(r.URL.Query().Get("exclude")) {
		excludeSet[id] = struct{}{}
	}

	var query string
	if cleanArtist != "" && !strings.EqualFold(cleanArtist, "SoundCloud") && !strings.EqualFold(cleanArtist, "Unknown Artist") {
		query = cleanArtist
	} else if cleanTitle != "" {
		query = cleanTitle
	}

	var tracks []models.Track
	if query != "" {
		if found, err := searchMusicWithSource(query, "all", limit*3); err == nil {
			tracks = filterRadioTracks(found, excludeSet, limit)
		}
	}

	// Если по артисту мало свежих треков — добираем из общей витрины
	if len(tracks) < limit {
		for _, t := range tracks {
			excludeSet[t.ID] = struct{}{}
		}
		fallbackPool, err := getMixedRecommendations(limit * 3)
		if err != nil || len(fallbackPool) == 0 {
			fallbackPool = getFallbackFeedTracks("all", limit*3)
		}
		extra := filterRadioTracks(fallbackPool, excludeSet, limit-len(tracks))
		tracks = append(tracks, extra...)
	}

	if len(tracks) > 0 {
		PrewarmTracks(tracks, 2)
	}

	json.NewEncoder(w).Encode(map[string]interface{}{
		"tracks": tracks,
		"query":  query,
	})
}
