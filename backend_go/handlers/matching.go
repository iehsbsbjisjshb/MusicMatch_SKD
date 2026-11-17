package handlers

import (
	"encoding/json"
	"math"
	"net/http"
	"strings"

	"musicmatch-backend/models"
)

// Вычисление сходства Жаккара
func jaccardSimilarity(a, b []string) (float64, []string) {
	setA := make(map[string]struct{}, len(a))
	for _, item := range a {
		setA[strings.ToLower(strings.TrimSpace(item))] = struct{}{}
	}

	setB := make(map[string]struct{}, len(b))
	for _, item := range b {
		setB[strings.ToLower(strings.TrimSpace(item))] = struct{}{}
	}

	if len(setA) == 0 && len(setB) == 0 {
		return 0.0, nil
	}

	var intersection []string
	for k := range setA {
		if _, ok := setB[k]; ok {
			intersection = append(intersection, k)
		}
	}

	unionSize := len(setA) + len(setB) - len(intersection)
	if unionSize == 0 {
		return 0.0, nil
	}

	score := float64(len(intersection)) / float64(unionSize)
	return math.Round(score*1000) / 1000, intersection
}

// Расчет общего совпадения вкусов
func calculateMatchScore(p1, p2 models.UserMusicProfile) map[string]interface{} {
	genreScore, commonGenres := jaccardSimilarity(p1.Genres, p2.Genres)
	artistScore, commonArtists := jaccardSimilarity(p1.Artists, p2.Artists)

	totalScore := math.Round((genreScore*0.4+artistScore*0.6)*1000) / 1000

	return map[string]interface{}{
		"score":          totalScore,
		"common_genres":  commonGenres,
		"common_artists": commonArtists,
		"genre_score":    genreScore,
		"artist_score":   artistScore,
	}
}

// POST /matching/score
func MatchScoreHandler(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, "Метод не поддерживается", http.StatusMethodNotAllowed)
		return
	}

	var req struct {
		ProfileA models.UserMusicProfile `json:"profile_a"`
		ProfileB models.UserMusicProfile `json:"profile_b"`
	}
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		http.Error(w, `{"detail":"Неверный JSON"}`, http.StatusBadRequest)
		return
	}

	res := calculateMatchScore(req.ProfileA, req.ProfileB)
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(res)
}

// GET /matching/candidates/{user_id}
func MatchCandidatesHandler(w http.ResponseWriter, r *http.Request) {
	parts := strings.Split(strings.Trim(r.URL.Path, "/"), "/")
	userID := "unknown"
	if len(parts) >= 3 {
		userID = parts[2]
	}

	// Возвращаем кандидатов для свайпов
	candidates := []map[string]interface{}{
		{
			"user": map[string]interface{}{
				"id":              "mock_user_1",
				"username":        "Алёна К.",
				"age":             23,
				"city":            "Москва",
				"favorite_genres": []string{"Инди-рок", "Джаз"},
				"public_key":      "mock_public_key_base64",
			},
			"common_genres":  []string{"Инди-рок"},
			"common_artists": []string{"Arctic Monkeys"},
			"score":          0.84,
		},
		{
			"user": map[string]interface{}{
				"id":              "mock_user_2",
				"username":        "Дмитрий В.",
				"age":             26,
				"city":            "Санкт-Петербург",
				"favorite_genres": []string{"Техно", "Электроника"},
				"public_key":      "mock_public_key_base64_2",
			},
			"common_genres":  []string{"Электроника"},
			"common_artists": []string{"Daft Punk"},
			"score":          0.72,
		},
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]interface{}{
		"user_id":    userID,
		"candidates": candidates,
	})
}
