package handlers

import (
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

func validateActiveTokenClaims(claims map[string]interface{}) (string, string) {
	sub, _ := claims["sub"].(string)
	sub = strings.TrimSpace(sub)
	if sub == "" {
		return "", "Невалидный токен"
	}
	if db.DB != nil {
		if db.IsUserDeleted(sub) {
			return "", "Аккаунт был удалён администратором"
		}
		if banned, reason := db.IsUserBanned(sub); banned {
			msg := "Ваш аккаунт заблокирован администратором"
			if strings.TrimSpace(reason) != "" {
				msg += ": " + strings.TrimSpace(reason)
			}
			return "", msg
		}
		if invAt := db.GetUserSessionInvalidatedAt(sub); invAt > 0 {
			var iatMs int64
			switch v := claims["iat_ms"].(type) {
			case float64:
				iatMs = int64(v)
			case int64:
				iatMs = v
			}
			if iatMs == 0 {
				switch v := claims["iat"].(type) {
				case float64:
					iatMs = int64(v) * 1000
				case int64:
					iatMs = v * 1000
				}
			}
			if iatMs == 0 || iatMs <= invAt {
				return "", "Ваша сессия была завершена администратором. Войдите снова."
			}
		}
	}
	return sub, ""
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
	sub, rejectReason := validateActiveTokenClaims(claims)
	if rejectReason != "" {
		return ""
	}
	return sub
}

func sanitizeStringSlice(items []string, maxCount, maxItemLen int) []string {
	out := make([]string, 0, len(items))
	seen := make(map[string]struct{}, len(items))
	for _, item := range items {
		cleaned := sanitizeServerPayload(item)
		if cleaned == "" {
			continue
		}
		if runes := []rune(cleaned); len(runes) > maxItemLen {
			cleaned = strings.TrimSpace(string(runes[:maxItemLen]))
		}
		if cleaned == "" {
			continue
		}
		key := strings.ToLower(cleaned)
		if _, dup := seen[key]; dup {
			continue
		}
		seen[key] = struct{}{}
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
		UserID:       userID,
		Age:          22,
		Gender:       "Не указан",
		TargetGender: "Все",
		Goal:         "Слушать музыку вместе 🎧",
		Photos:       []string{},
		Genres:       []string{},
		Artists:      []string{},
		Tracks:       []string{},
		IsActive:     true,
		HasProfile:   false,
	}
	if db.DB == nil || userID == "" {
		return p
	}

	var username, displayName, userAvatar, userBio, bannerURL string
	var bannerGrad int
	_ = db.DB.QueryRow(
		"SELECT username, COALESCE(NULLIF(display_name, ''), username), COALESCE(avatar_url, ''), COALESCE(bio, ''), COALESCE(banner_url, ''), COALESCE(banner_grad, 0) FROM users WHERE id = ?",
		userID,
	).Scan(&username, &displayName, &userAvatar, &userBio, &bannerURL, &bannerGrad)
	p.Username = username
	p.DisplayName = displayName
	p.AvatarURL = userAvatar
	p.Bio = userBio
	p.BannerURL = bannerURL
	p.BannerGrad = bannerGrad

	var genresJSON, artistsJSON, tracksJSON, photosJSON, gender, targetGender, goal, profBio, profAvatar string
	var isActiveInt int
	err := db.DB.QueryRow(`
		SELECT age, city, COALESCE(bio, ''), COALESCE(avatar_url, ''), gender, target_gender, goal, photos_json, genres_json, artists_json, tracks_json, is_active
		FROM user_profiles WHERE user_id = ?
	`, userID).Scan(&p.Age, &p.City, &profBio, &profAvatar, &gender, &targetGender, &goal, &photosJSON, &genresJSON, &artistsJSON, &tracksJSON, &isActiveInt)
	if err == nil {
		p.HasProfile = true
		p.Gender = gender
		p.TargetGender = targetGender
		if strings.TrimSpace(profBio) != "" {
			p.Bio = profBio
		}
		if strings.TrimSpace(profAvatar) != "" && p.AvatarURL == "" {
			p.AvatarURL = profAvatar
		}
		if goal != "" {
			p.Goal = goal
		}
		p.IsActive = (isActiveInt == 1)
		_ = json.Unmarshal([]byte(photosJSON), &p.Photos)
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
		targetID := strings.TrimSpace(r.URL.Query().Get("user_id"))
		if targetID == "" || targetID == callerID {
			prof := loadUserMusicProfile(callerID)
			json.NewEncoder(w).Encode(prof)
			return
		}

		// Просмотр публичного профиля собеседника (с расчётом музыкального совпадения)
		targetProf := loadUserMusicProfile(targetID)
		if targetProf.Username == "" {
			sendJSONError(w, "Пользователь не найден", http.StatusNotFound)
			return
		}
		myProf := loadUserMusicProfile(callerID)
		matchRes := calculateMatchScore(myProf, targetProf)
		json.NewEncoder(w).Encode(map[string]interface{}{
			"user_id":        targetProf.UserID,
			"username":       targetProf.Username,
			"display_name":   targetProf.DisplayName,
			"age":            targetProf.Age,
			"city":           targetProf.City,
			"bio":            targetProf.Bio,
			"gender":         targetProf.Gender,
			"target_gender":  targetProf.TargetGender,
			"goal":           targetProf.Goal,
			"avatar_url":     targetProf.AvatarURL,
			"banner_url":     targetProf.BannerURL,
			"banner_grad":    targetProf.BannerGrad,
			"photos":         targetProf.Photos,
			"genres":         targetProf.Genres,
			"artists":        targetProf.Artists,
			"has_profile":    targetProf.HasProfile,
			"is_online":      ChatHub.IsOnline(targetID),
			"match_score":    matchRes["score"],
			"common_genres":  matchRes["common_genres"],
			"common_artists": matchRes["common_artists"],
		})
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
	req.Gender = sanitizeServerPayload(req.Gender)
	if len(req.Gender) > 50 {
		req.Gender = req.Gender[:50]
	}
	req.TargetGender = sanitizeServerPayload(req.TargetGender)
	if len(req.TargetGender) > 50 {
		req.TargetGender = req.TargetGender[:50]
	}
	req.Goal = sanitizeServerPayload(req.Goal)
	if len(req.Goal) > 100 {
		req.Goal = req.Goal[:100]
	}
	if req.Goal == "" {
		req.Goal = "Слушать музыку вместе 🎧"
	}
	req.AvatarURL = strings.TrimSpace(req.AvatarURL)
	if !isSafeAvatarURL(req.AvatarURL) {
		sendJSONError(w, "Недопустимый URL аватара (разрешен только HTTPS)", http.StatusBadRequest)
		return
	}

	req.Genres = sanitizeStringSlice(req.Genres, 30, 80)
	req.Artists = sanitizeStringSlice(req.Artists, 30, 80)
	req.Tracks = sanitizeStringSlice(req.Tracks, 30, 80)
	req.Photos = sanitizeStringSlice(req.Photos, 6, 512)

	genresBytes, _ := json.Marshal(req.Genres)
	artistsBytes, _ := json.Marshal(req.Artists)
	tracksBytes, _ := json.Marshal(req.Tracks)
	photosBytes, _ := json.Marshal(req.Photos)

	isActiveInt := 1
	if !req.IsActive && req.HasProfile {
		isActiveInt = 0
	}

	if db.DB != nil {
		// Если передано имя, обновляем и базовый профиль пользователя
		if req.DisplayName != "" {
			_, _ = db.DB.Exec("UPDATE users SET display_name = ? WHERE id = ?", sanitizeServerPayload(req.DisplayName), callerID)
		}
		if req.AvatarURL != "" {
			_, _ = db.DB.Exec("UPDATE users SET avatar_url = ? WHERE id = ?", req.AvatarURL, callerID)
		}

		_, err := db.DB.Exec(`
			INSERT INTO user_profiles (user_id, age, city, bio, avatar_url, gender, target_gender, goal, photos_json, genres_json, artists_json, tracks_json, is_active, updated_at)
			VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
			ON CONFLICT(user_id) DO UPDATE SET
				age = excluded.age,
				city = excluded.city,
				bio = excluded.bio,
				avatar_url = excluded.avatar_url,
				gender = excluded.gender,
				target_gender = excluded.target_gender,
				goal = excluded.goal,
				photos_json = excluded.photos_json,
				genres_json = excluded.genres_json,
				artists_json = excluded.artists_json,
				tracks_json = excluded.tracks_json,
				is_active = excluded.is_active,
				updated_at = CURRENT_TIMESTAMP
		`, callerID, req.Age, strings.TrimSpace(req.City), strings.TrimSpace(req.Bio), strings.TrimSpace(req.AvatarURL),
			strings.TrimSpace(req.Gender), strings.TrimSpace(req.TargetGender), strings.TrimSpace(req.Goal),
			string(photosBytes), string(genresBytes), string(artistsBytes), string(tracksBytes), isActiveInt)
		if err != nil {
			sendJSONError(w, "Ошибка сохранения профиля: "+err.Error(), http.StatusInternalServerError)
			return
		}
	}

	req.UserID = callerID
	req.HasProfile = true
	req.IsActive = (isActiveInt == 1)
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

	// Загружаем только РЕАЛЬНЫХ пользователей, заполнивших анкету поиска (user_profiles)!
	if db.DB != nil {
		rows, err := db.DB.Query(`
			SELECT u.id, u.username, COALESCE(u.display_name, u.username), COALESCE(u.public_key, ''),
			       p.age, COALESCE(p.city, ''), COALESCE(p.bio, ''),
			       COALESCE(p.avatar_url, u.avatar_url, ''),
			       COALESCE(p.gender, ''), COALESCE(p.target_gender, ''),
			       COALESCE(p.goal, 'Слушать музыку вместе 🎧'),
			       COALESCE(p.photos_json, '[]'),
			       COALESCE(p.genres_json, '[]'),
			       COALESCE(p.artists_json, '[]')
			FROM users u
			INNER JOIN user_profiles p ON u.id = p.user_id
			WHERE u.id != ?
			  AND COALESCE(p.is_active, 1) = 1
			  AND u.id NOT IN (SELECT target_id FROM swipes WHERE user_id = ?)
			ORDER BY p.updated_at DESC
			LIMIT 50
		`, userID, userID)
		if err == nil {
			defer rows.Close()
			for rows.Next() {
				var (
					id, username, displayName, pubKey, city, bio, avatarURL string
					gender, targetGender, goal, photosJSON, genresJSON, artistsJSON string
					age                                                             int
				)
				if err := rows.Scan(
					&id, &username, &displayName, &pubKey,
					&age, &city, &bio, &avatarURL,
					&gender, &targetGender, &goal,
					&photosJSON, &genresJSON, &artistsJSON,
				); err != nil {
					continue
				}

				var photos, genres, artists []string
				_ = json.Unmarshal([]byte(photosJSON), &photos)
				_ = json.Unmarshal([]byte(genresJSON), &genres)
				_ = json.Unmarshal([]byte(artistsJSON), &artists)

				otherProfile := models.UserMusicProfile{
					UserID:  id,
					Genres:  genres,
					Artists: artists,
				}
				matchRes := calculateMatchScore(myProfile, otherProfile)
				score, _ := matchRes["score"].(float64)
				if score < 0.20 && (len(genres) > 0 || len(artists) > 0) {
					score = 0.45
				} else if score < 0.10 {
					score = 0.35
				}

				candidates = append(candidates, map[string]interface{}{
					"user": map[string]interface{}{
						"id":              id,
						"username":        username,
						"display_name":    displayName,
						"age":             age,
						"gender":          gender,
						"target_gender":   targetGender,
						"city":            city,
						"bio":             bio,
						"goal":            goal,
						"avatar_url":      avatarURL,
						"photos":          photos,
						"favorite_genres": genres,
						"artists":         artists,
						"public_key":      pubKey,
					},
					"common_genres":  matchRes["common_genres"],
					"common_artists": matchRes["common_artists"],
					"score":          score,
				})
			}
		}
	}

	// Сортируем реальных кандидатов по убыванию score
	sort.Slice(candidates, func(i, j int) bool {
		si, _ := candidates[i]["score"].(float64)
		sj, _ := candidates[j]["score"].(float64)
		return si > sj
	})

	// Возвращаем строго реальных пользователей, никаких моковых/демо-анкет
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]interface{}{
		"user_id":     userID,
		"candidates":  candidates,
		"has_profile": myProfile.HasProfile,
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
		if db.DB != nil {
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

// GET /matching/likes-received — список пользователей, которые лайкнули текущего пользователя, и взаимных пар
func MatchLikesReceivedHandler(w http.ResponseWriter, r *http.Request) {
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

	pendingLikes := make([]map[string]interface{}, 0)
	mutualMatches := make([]map[string]interface{}, 0)

	if db.DB != nil {
		myProfile := loadUserMusicProfile(callerID)

		// Загружаем свои свайпы для определения взаимных лайков и пропущенных
		mySwipes := make(map[string]string)
		if sRows, err := db.DB.Query(`SELECT target_id, action FROM swipes WHERE user_id = ?`, callerID); err == nil {
			for sRows.Next() {
				var targetID, act string
				if err := sRows.Scan(&targetID, &act); err == nil {
					mySwipes[targetID] = act
				}
			}
			sRows.Close()
		}

		rows, err := db.DB.Query(`
			SELECT s.user_id, s.action, s.created_at,
			       u.username, COALESCE(u.display_name, ''), COALESCE(u.public_key, ''),
			       COALESCE(p.age, 22), COALESCE(p.city, ''), COALESCE(p.bio, ''),
			       COALESCE(NULLIF(p.avatar_url, ''), COALESCE(u.avatar_url, '')),
			       COALESCE(p.gender, ''), COALESCE(p.target_gender, ''), COALESCE(p.goal, ''),
			       COALESCE(p.photos_json, '[]'), COALESCE(p.genres_json, '[]'), COALESCE(p.artists_json, '[]')
			FROM swipes s
			INNER JOIN users u ON u.id = s.user_id
			LEFT JOIN user_profiles p ON p.user_id = u.id
			WHERE s.target_id = ?
			  AND s.action IN ('like', 'superlike')
			ORDER BY s.created_at DESC
			LIMIT 100
		`, callerID)
		if err == nil {
			defer rows.Close()
			seen := make(map[string]bool)
			for rows.Next() {
				var (
					id, swipeAction, swipedAt                                       string
					username, displayName, pubKey, city, bio, avatarURL             string
					gender, targetGender, goal, photosJSON, genresJSON, artistsJSON string
					age                                                             int
				)
				if err := rows.Scan(
					&id, &swipeAction, &swipedAt,
					&username, &displayName, &pubKey,
					&age, &city, &bio, &avatarURL,
					&gender, &targetGender, &goal,
					&photosJSON, &genresJSON, &artistsJSON,
				); err != nil {
					continue
				}
				if seen[id] {
					continue
				}
				seen[id] = true

				myAction := mySwipes[id]
				if myAction == "pass" {
					continue
				}

				var photos, genres, artists []string
				_ = json.Unmarshal([]byte(photosJSON), &photos)
				_ = json.Unmarshal([]byte(genresJSON), &genres)
				_ = json.Unmarshal([]byte(artistsJSON), &artists)

				otherProfile := models.UserMusicProfile{
					UserID:  id,
					Genres:  genres,
					Artists: artists,
				}
				matchRes := calculateMatchScore(myProfile, otherProfile)
				score, _ := matchRes["score"].(float64)
				if score < 0.20 && (len(genres) > 0 || len(artists) > 0) {
					score = 0.45
				} else if score < 0.10 {
					score = 0.35
				}

				isMatched := myAction == "like" || myAction == "superlike"
				item := map[string]interface{}{
					"user": map[string]interface{}{
						"id":              id,
						"username":        username,
						"display_name":    displayName,
						"age":             age,
						"gender":          gender,
						"target_gender":   targetGender,
						"city":            city,
						"bio":             bio,
						"goal":            goal,
						"avatar_url":      avatarURL,
						"photos":          photos,
						"favorite_genres": genres,
						"artists":         artists,
						"public_key":      pubKey,
					},
					"common_genres":  matchRes["common_genres"],
					"common_artists": matchRes["common_artists"],
					"score":          score,
					"swipe_action":   swipeAction,
					"swiped_at":      swipedAt,
					"is_matched":     isMatched,
					"is_online":      ChatHub.IsOnline(id),
				}

				if isMatched {
					mutualMatches = append(mutualMatches, item)
				} else {
					pendingLikes = append(pendingLikes, item)
				}
			}
		}
	}

	json.NewEncoder(w).Encode(map[string]interface{}{
		"likes":         pendingLikes,
		"matches":       mutualMatches,
		"pending_count": len(pendingLikes),
	})
}
