package handlers

import (
	"database/sql"
	"encoding/json"
	"math"
	"net/http"
	"sort"
	"strings"
	"time"

	"musicmatch-backend/db"
	"musicmatch-backend/models"
)

// Вычисление сходства Жаккара
func jaccardSimilarity(a, b []string) (float64, []string) {
	setA := make(map[string]struct{}, len(a))
	origA := make(map[string]string, len(a))
	for _, item := range a {
		trimmed := strings.TrimSpace(item)
		if trimmed == "" {
			continue
		}
		key := strings.ToLower(trimmed)
		setA[key] = struct{}{}
		origA[key] = trimmed
	}

	setB := make(map[string]struct{}, len(b))
	for _, item := range b {
		trimmed := strings.TrimSpace(item)
		if trimmed == "" {
			continue
		}
		setB[strings.ToLower(trimmed)] = struct{}{}
	}

	if len(setA) == 0 && len(setB) == 0 {
		return 0.0, []string{}
	}

	intersection := make([]string, 0)
	for k := range setA {
		if _, ok := setB[k]; ok {
			intersection = append(intersection, origA[k])
		}
	}

	unionSize := len(setA) + len(setB) - len(intersection)
	if unionSize == 0 {
		return 0.0, []string{}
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
	if err := decodeJSONLimited(w, r, &req, 64*1024); err != nil {
		http.Error(w, `{"detail":"Неверный JSON"}`, http.StatusBadRequest)
		return
	}

	res := calculateMatchScore(req.ProfileA, req.ProfileB)
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(res)
}

func extractBearerUserID(r *http.Request) string {
	authHeader := r.Header.Get("Authorization")
	if !strings.HasPrefix(authHeader, "Bearer ") {
		return ""
	}
	tokenStr := strings.TrimPrefix(authHeader, "Bearer ")
	if tokenStr == "" {
		return ""
	}
	claims, err := VerifyToken(tokenStr)
	if err != nil {
		return ""
	}
	sub, _ := claims["sub"].(string)
	return sub
}

func sanitizeStringSlice(items []string, maxCount, maxItemLen int) []string {
	out := make([]string, 0, len(items))
	for _, item := range items {
		cleaned := sanitizeServerPayload(item)
		if cleaned == "" {
			continue
		}
		if len(cleaned) > maxItemLen {
			cleaned = cleaned[:maxItemLen]
		}
		out = append(out, cleaned)
		if len(out) >= maxCount {
			break
		}
	}
	return out
}

func isSafeAvatarURL(raw string) bool {
	u := strings.TrimSpace(raw)
	if u == "" {
		return true
	}
	return strings.HasPrefix(strings.ToLower(u), "https://") && len(u) <= 512
}

func loadUserMusicProfile(userID string) models.UserMusicProfile {
	p := models.UserMusicProfile{
		UserID:  userID,
		Age:     22,
		Genres:  []string{"Инди-рок", "Электроника", "Поп"},
		Artists: []string{"Arctic Monkeys", "Daft Punk"},
		Tracks:  []string{},
	}
	if db.DB == nil || userID == "" {
		return p
	}
	var genresJSON, artistsJSON, tracksJSON string
	err := db.DB.QueryRow(
		"SELECT age, city, bio, avatar_url, genres_json, artists_json, tracks_json FROM user_profiles WHERE user_id = ?",
		userID,
	).Scan(&p.Age, &p.City, &p.Bio, &p.AvatarURL, &genresJSON, &artistsJSON, &tracksJSON)
	if err == nil {
		_ = json.Unmarshal([]byte(genresJSON), &p.Genres)
		_ = json.Unmarshal([]byte(artistsJSON), &p.Artists)
		_ = json.Unmarshal([]byte(tracksJSON), &p.Tracks)
	}
	return p
}

// GET / POST /matching/profile — получение или обновление музыкального профиля пользователя
func MatchProfileHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")

	callerID := extractBearerUserID(r)
	if callerID == "" {
		sendJSONError(w, "Требуется авторизация", http.StatusUnauthorized)
		return
	}

	if r.Method == http.MethodGet {
		prof := loadUserMusicProfile(callerID)
		json.NewEncoder(w).Encode(prof)
		return
	}

	if r.Method != http.MethodPost && r.Method != http.MethodPut {
		sendJSONError(w, "Метод не поддерживается", http.StatusMethodNotAllowed)
		return
	}

	var req models.UserMusicProfile
	if err := decodeJSONLimited(w, r, &req, 64*1024); err != nil {
		sendJSONError(w, "Неверный JSON", http.StatusBadRequest)
		return
	}
	if req.Age < 14 || req.Age > 99 {
		req.Age = 22
	}
	req.City = sanitizeServerPayload(req.City)
	if len(req.City) > 100 {
		req.City = req.City[:100]
	}
	req.Bio = sanitizeServerPayload(req.Bio)
	if len(req.Bio) > 500 {
		req.Bio = req.Bio[:500]
	}
	req.AvatarURL = strings.TrimSpace(req.AvatarURL)
	if !isSafeAvatarURL(req.AvatarURL) {
		sendJSONError(w, "Недопустимый URL аватара (разрешен только HTTPS)", http.StatusBadRequest)
		return
	}
	req.Genres = sanitizeStringSlice(req.Genres, 30, 80)
	req.Artists = sanitizeStringSlice(req.Artists, 30, 80)
	req.Tracks = sanitizeStringSlice(req.Tracks, 30, 80)

	genresBytes, _ := json.Marshal(req.Genres)
	artistsBytes, _ := json.Marshal(req.Artists)
	tracksBytes, _ := json.Marshal(req.Tracks)

	if db.DB != nil {
		_, err := db.DB.Exec(`
			INSERT INTO user_profiles (user_id, age, city, bio, avatar_url, genres_json, artists_json, tracks_json, updated_at)
			VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
			ON CONFLICT(user_id) DO UPDATE SET
				age = excluded.age,
				city = excluded.city,
				bio = excluded.bio,
				avatar_url = excluded.avatar_url,
				genres_json = excluded.genres_json,
				artists_json = excluded.artists_json,
				tracks_json = excluded.tracks_json,
				updated_at = excluded.updated_at
		`, callerID, req.Age, strings.TrimSpace(req.City), strings.TrimSpace(req.Bio), strings.TrimSpace(req.AvatarURL),
			string(genresBytes), string(artistsBytes), string(tracksBytes), time.Now().UTC())
		if err != nil {
			sendJSONError(w, "Ошибка сохранения профиля", http.StatusInternalServerError)
			return
		}
	}

	req.UserID = callerID
	json.NewEncoder(w).Encode(req)
}

// GET /matching/candidates/{user_id}
func MatchCandidatesHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")

	callerID := extractBearerUserID(r)
	if callerID == "" {
		sendJSONError(w, "Требуется авторизация", http.StatusUnauthorized)
		return
	}
	userID := callerID

	myProfile := loadUserMusicProfile(userID)
	candidates := make([]map[string]interface{}, 0)

	// 1. Загружаем реальных зарегистрированных пользователей из БД (исключая уже просмотренных) и считаем коэффициент Жаккара
	if db.DB != nil {
		rows, err := db.DB.Query(`
			SELECT u.id, u.username, COALESCE(u.public_key, ''),
			       COALESCE(p.age, 22), COALESCE(p.city, 'MusicMatch'),
			       COALESCE(p.bio, 'Слушаю музыку в MusicMatch 🎵'),
			       COALESCE(p.avatar_url, ''),
			       COALESCE(p.genres_json, '["Инди-рок","Электроника","Поп"]'),
			       COALESCE(p.artists_json, '["Arctic Monkeys","Daft Punk"]')
			FROM users u
			LEFT JOIN user_profiles p ON u.id = p.user_id
			WHERE u.id != ?
			  AND u.id NOT IN (SELECT target_id FROM swipes WHERE user_id = ?)
			ORDER BY u.created_at DESC
			LIMIT 50
		`, userID, userID)
		if err == nil {
			defer rows.Close()
			idx := 1
			for rows.Next() {
				var (
					id, username, pubKey, city, bio, avatarURL, genresJSON, artistsJSON string
					age                                                                 int
				)
				if err := rows.Scan(&id, &username, &pubKey, &age, &city, &bio, &avatarURL, &genresJSON, &artistsJSON); err != nil {
					continue
				}
				var genres, artists []string
				_ = json.Unmarshal([]byte(genresJSON), &genres)
				_ = json.Unmarshal([]byte(artistsJSON), &artists)
				if len(genres) == 0 {
					genres = []string{"Поп", "Инди-рок", "Электроника"}
				}
				if len(artists) == 0 {
					artists = []string{"The Weeknd", "Daft Punk"}
				}
				if avatarURL == "" {
					avatarURL = "https://i.pravatar.cc/300?img=" + string(rune('0'+(idx%9)+1))
				}
				idx++

				otherProfile := models.UserMusicProfile{
					UserID:  id,
					Genres:  genres,
					Artists: artists,
				}
				matchRes := calculateMatchScore(myProfile, otherProfile)
				score, _ := matchRes["score"].(float64)
				if score < 0.35 {
					score = 0.55 // Базовая совместимость для новых пользователей без заполненной анкеты
				}

				candidates = append(candidates, map[string]interface{}{
					"user": map[string]interface{}{
						"id":              id,
						"username":        username,
						"age":             age,
						"city":            city,
						"bio":             bio,
						"avatar_url":      avatarURL,
						"favorite_genres": genres,
						"public_key":      pubKey,
					},
					"common_genres":  matchRes["common_genres"],
					"common_artists": matchRes["common_artists"],
					"score":          score,
				})
			}
		} else if err != sql.ErrNoRows {
			// игнорируем и переходим к демо-анкетам
		}
	}

	// Сортируем реальных кандидатов по убыванию score
	sort.Slice(candidates, func(i, j int) bool {
		si, _ := candidates[i]["score"].(float64)
		sj, _ := candidates[j]["score"].(float64)
		return si > sj
	})

	// 2. Дополняем демо-анкетами, если в базе пока мало пользователей
	if len(candidates) < 2 {
		demoCandidates := []map[string]interface{}{
			{
				"user": map[string]interface{}{
					"id":              "mock_user_1",
					"username":        "Алёна К.",
					"age":             23,
					"city":            "Москва",
					"bio":             "Люблю инди-рок и джаз в хороший дождливый день ☔",
					"avatar_url":      "https://i.pravatar.cc/300?img=1",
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
					"bio":             "Электронная музыка и техно — моё всё 🎛️",
					"avatar_url":      "https://i.pravatar.cc/300?img=3",
					"favorite_genres": []string{"Техно", "Электроника"},
					"public_key":      "mock_public_key_base64_2",
				},
				"common_genres":  []string{"Электроника"},
				"common_artists": []string{"Daft Punk"},
				"score":          0.72,
			},
		}
		candidates = append(candidates, demoCandidates...)
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]interface{}{
		"user_id":    userID,
		"candidates": candidates,
	})
}

// POST /matching/swipe — сохраняет свайп и проверяет взаимный лайк (матч)
func MatchSwipeHandler(w http.ResponseWriter, r *http.Request) {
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

	var req struct {
		TargetID string `json:"target_id"`
		Action   string `json:"action"` // like, pass, superlike
	}
	if err := decodeJSONLimited(w, r, &req, 8*1024); err != nil {
		sendJSONError(w, "Неверный JSON", http.StatusBadRequest)
		return
	}

	req.TargetID = strings.TrimSpace(req.TargetID)
	req.Action = strings.ToLower(strings.TrimSpace(req.Action))
	if req.TargetID == "" || req.TargetID == callerID {
		sendJSONError(w, "Некорректный target_id", http.StatusBadRequest)
		return
	}
	if req.Action != "like" && req.Action != "pass" && req.Action != "superlike" {
		sendJSONError(w, "Недопустимое действие", http.StatusBadRequest)
		return
	}

	if db.DB != nil {
		_, err := db.DB.Exec(`
			INSERT INTO swipes (user_id, target_id, action, created_at)
			VALUES (?, ?, ?, ?)
			ON CONFLICT(user_id, target_id) DO UPDATE SET action = excluded.action, created_at = excluded.created_at
		`, callerID, req.TargetID, req.Action, time.Now().UTC())
		if err != nil {
			sendJSONError(w, "Ошибка сохранения свайпа", http.StatusInternalServerError)
			return
		}
	}

	matched := false
	if req.Action == "like" || req.Action == "superlike" {
		if strings.HasPrefix(req.TargetID, "mock_user_") {
			matched = true
		} else if db.DB != nil {
			var dummy int
			err := db.DB.QueryRow(
				"SELECT 1 FROM swipes WHERE user_id = ? AND target_id = ? AND action IN ('like', 'superlike') LIMIT 1",
				req.TargetID, callerID,
			).Scan(&dummy)
			if err == nil {
				matched = true
				u1, u2 := callerID, req.TargetID
				if u1 > u2 {
					u1, u2 = u2, u1
				}
				_, _ = db.DB.Exec(
					"INSERT INTO matches (id, user1_id, user2_id, created_at) VALUES (?, ?, ?, ?) ON CONFLICT(user1_id, user2_id) DO NOTHING",
					u1+"_"+u2, u1, u2, time.Now().UTC(),
				)
			}
		}
	}

	json.NewEncoder(w).Encode(map[string]interface{}{
		"status":    "ok",
		"target_id": req.TargetID,
		"action":    req.Action,
		"matched":   matched,
	})
}

func appendUniqueLimited(list []string, val string, max int) []string {
	val = strings.TrimSpace(val)
	if val == "" || strings.EqualFold(val, "Unknown Artist") {
		return list
	}
	for _, item := range list {
		if strings.EqualFold(item, val) {
			return list
		}
	}
	list = append([]string{val}, list...)
	if len(list) > max {
		list = list[:max]
	}
	return list
}

// POST /matching/listen — автоматически обогащает музыкальный профиль прослушанными артистами и жанрами
func MatchListenHandler(w http.ResponseWriter, r *http.Request) {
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

	var req struct {
		Artist string   `json:"artist"`
		Genres []string `json:"genres"`
	}
	if err := decodeJSONLimited(w, r, &req, 16*1024); err != nil {
		sendJSONError(w, "Неверный JSON", http.StatusBadRequest)
		return
	}
	req.Artist = sanitizeServerPayload(req.Artist)
	if len(req.Artist) > 80 {
		req.Artist = req.Artist[:80]
	}
	req.Genres = sanitizeStringSlice(req.Genres, 10, 80)

	prof := loadUserMusicProfile(callerID)
	prof.Artists = appendUniqueLimited(prof.Artists, req.Artist, 30)
	for _, g := range req.Genres {
		prof.Genres = appendUniqueLimited(prof.Genres, g, 15)
	}

	genresBytes, _ := json.Marshal(prof.Genres)
	artistsBytes, _ := json.Marshal(prof.Artists)
	tracksBytes, _ := json.Marshal(prof.Tracks)

	if db.DB != nil {
		_, _ = db.DB.Exec(`
			INSERT INTO user_profiles (user_id, age, city, bio, avatar_url, genres_json, artists_json, tracks_json, updated_at)
			VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
			ON CONFLICT(user_id) DO UPDATE SET
				genres_json = excluded.genres_json,
				artists_json = excluded.artists_json,
				updated_at = excluded.updated_at
		`, callerID, prof.Age, prof.City, prof.Bio, prof.AvatarURL,
			string(genresBytes), string(artistsBytes), string(tracksBytes), time.Now().UTC())
	}

	json.NewEncoder(w).Encode(map[string]interface{}{
		"status":  "ok",
		"artists": prof.Artists,
		"genres":  prof.Genres,
	})
}
