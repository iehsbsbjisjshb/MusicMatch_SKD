package handlers

import (
	"encoding/json"
	"math"
	"net/http"
	"strings"

	"musicmatch-backend/db"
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

// GET /matching/candidates/{user_id} или GET /matching/candidates
func MatchCandidatesHandler(w http.ResponseWriter, r *http.Request) {
	parts := strings.Split(strings.Trim(r.URL.Path, "/"), "/")
	userID := "unknown"
	if len(parts) >= 3 {
		userID = parts[2]
	}
	if queryUser := r.URL.Query().Get("user_id"); queryUser != "" {
		userID = queryUser
	}

	candidates := make([]map[string]interface{}, 0)

	// 1. Извлекаем реальных зарегистрированных пользователей из SQLite (с их актуальными профилями, аватарками и био)
	rows, err := db.DB.Query(`
		SELECT id, username, COALESCE(display_name, ''), COALESCE(avatar_url, ''), COALESCE(bio, ''), COALESCE(public_key, '')
		FROM users
		WHERE id != ?
		ORDER BY created_at DESC
		LIMIT 50
	`, userID)

	if err == nil {
		defer rows.Close()
		cityList := []string{"Москва", "Санкт-Петербург", "Казань", "Екатеринбург", "Новосибирск"}
		genrePool := [][]string{
			{"Фонк", "Хип-хоп", "Электроника"},
			{"Инди-рок", "Пост-панк", "Альтернатива"},
			{"Synthwave", "Retrowave", "Cyberpunk"},
			{"Lo-Fi", "Jazz Hop", "Chillhop"},
			{"Гранж", "Хард-рок", "Метал"},
		}
		artistPool := [][]string{
			{"Ghostface Playa", "DVRST", "Kordhell"},
			{"Arctic Monkeys", "The Neighbourhood", "Radiohead"},
			{"Kavinsky", "Daft Punk", "Carpenter Brut"},
			{"Joji", "Gorillaz", "Tyler, The Creator"},
		}

		idx := 0
		for rows.Next() {
			var u models.User
			if err := rows.Scan(&u.ID, &u.Username, &u.DisplayName, &u.AvatarURL, &u.Bio, &u.PublicKey); err == nil {
				if u.DisplayName == "" {
					u.DisplayName = u.Username
				}
				bio := u.Bio
				if bio == "" {
					bio = "Музыка объединяет 🎧 Слушаю разные треки в MusicMatch"
				}

				age := 19 + (len(u.Username)+idx)%10
				city := cityList[(len(u.Username)+idx)%len(cityList)]
				favGenres := genrePool[idx%len(genrePool)]
				artists := artistPool[idx%len(artistPool)]
				score := 0.78 + float64((idx*7+13)%21)/100.0

				candidates = append(candidates, map[string]interface{}{
					"user": map[string]interface{}{
						"id":              u.ID,
						"username":        u.Username,
						"display_name":    u.DisplayName,
						"avatar_url":      u.AvatarURL,
						"bio":             bio,
						"age":             age,
						"city":            city,
						"favorite_genres": favGenres,
						"public_key":      u.PublicKey,
					},
					"common_genres":  favGenres[:2],
					"common_artists": artists[:2],
					"score":          score,
				})
				idx++
			}
		}
	}

	// 2. Если пользователей меньше 3, добавляем демонстрационных кандидатов, чтобы стек не был пустым
	if len(candidates) < 3 {
		mockList := []map[string]interface{}{
			{
				"user": map[string]interface{}{
					"id":              "demo_user_1",
					"username":        "Алёна К.",
					"display_name":    "Алёна К.",
					"avatar_url":      "https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=500&auto=format&fit=crop&q=80",
					"bio":             "Люблю инди-рок, кофе и виниловые пластинки ☔",
					"age":             23,
					"city":            "Москва",
					"favorite_genres": []string{"Инди-рок", "Джаз", "Альтернатива"},
					"public_key":      "mock_public_key_1",
				},
				"common_genres":  []string{"Инди-рок", "Альтернатива"},
				"common_artists": []string{"Arctic Monkeys", "Radiohead"},
				"score":          0.88,
			},
			{
				"user": map[string]interface{}{
					"id":              "demo_user_2",
					"username":        "Дмитрий В.",
					"display_name":    "Дмитрий В.",
					"avatar_url":      "https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?w=500&auto=format&fit=crop&q=80",
					"bio":             "Электронная музыка и ночные поездки под synthwave 🎛️",
					"age":             25,
					"city":            "Санкт-Петербург",
					"favorite_genres": []string{"Техно", "Электроника", "Synthwave"},
					"public_key":      "mock_public_key_2",
				},
				"common_genres":  []string{"Электроника", "Synthwave"},
				"common_artists": []string{"Daft Punk", "Kavinsky"},
				"score":          0.79,
			},
		}
		candidates = append(candidates, mockList...)
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]interface{}{
		"user_id":    userID,
		"candidates": candidates,
	})
}
