package handlers

import (
	"database/sql"
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
	"time"

	"musicmatch-backend/db"
	"musicmatch-backend/models"

	"github.com/google/uuid"
)

// ExtractUserID извлекает ID текущего пользователя из JWT токена
func ExtractUserID(r *http.Request) (string, error) {
	tokenStr := r.URL.Query().Get("token")
	if tokenStr == "" {
		authHeader := r.Header.Get("Authorization")
		if strings.HasPrefix(authHeader, "Bearer ") {
			tokenStr = strings.TrimPrefix(authHeader, "Bearer ")
		}
	}
	if tokenStr == "" {
		return "", fmt.Errorf("отсутствует токен авторизации")
	}

	claims, err := VerifyToken(tokenStr)
	if err != nil {
		return "", fmt.Errorf("невалидный токен: %w", err)
	}

	sub, ok := claims["sub"].(string)
	if !ok || sub == "" {
		return "", fmt.Errorf("не найден идентификатор пользователя в токене")
	}
	return sub, nil
}

// EnsureFavoritesPlaylist гарантирует, что у пользователя существует системный плейлист «Понравившиеся треки»
func EnsureFavoritesPlaylist(userID string) (string, error) {
	if db.DB == nil {
		return "", fmt.Errorf("база данных не подключена")
	}

	var id string
	err := db.DB.QueryRow("SELECT id FROM playlists WHERE user_id = ? AND is_system = 1 LIMIT 1", userID).Scan(&id)
	if err == nil {
		return id, nil
	}

	if err == sql.ErrNoRows {
		newID := uuid.New().String()
		_, insertErr := db.DB.Exec(
			"INSERT INTO playlists (id, user_id, title, description, is_system, created_at) VALUES (?, ?, ?, ?, 1, CURRENT_TIMESTAMP)",
			newID, userID, "Понравившиеся треки", "Ваши любимые композиции с сердечком",
		)
		if insertErr != nil {
			return "", insertErr
		}
		return newID, nil
	}

	return "", err
}

// PlaylistsHandler обрабатывает GET /playlists и POST /playlists
func PlaylistsHandler(w http.ResponseWriter, r *http.Request) {
	userID, err := ExtractUserID(r)
	if err != nil {
		sendJSONError(w, err.Error(), http.StatusUnauthorized)
		return
	}

	// Гарантируем наличие плейлиста "Понравившиеся треки"
	_, _ = EnsureFavoritesPlaylist(userID)

	switch r.Method {
	case http.MethodGet:
		// Список всех плейлистов пользователя (системный "Понравившиеся треки" всегда идет первым)
		rows, err := db.DB.Query(
			`SELECT p.id, p.user_id, p.title, p.description, p.is_system, p.created_at,
			        (SELECT COUNT(*) FROM playlist_tracks pt WHERE pt.playlist_id = p.id) as track_count
			 FROM playlists p
			 WHERE p.user_id = ?
			 ORDER BY p.is_system DESC, p.created_at DESC`,
			userID,
		)
		if err != nil {
			sendJSONError(w, "Ошибка получения плейлистов: "+err.Error(), http.StatusInternalServerError)
			return
		}
		defer rows.Close()

		playlists := make([]models.Playlist, 0)
		for rows.Next() {
			var p models.Playlist
			var isSysInt int
			var createdAt string
			if err := rows.Scan(&p.ID, &p.UserID, &p.Title, &p.Description, &isSysInt, &createdAt, &p.TrackCount); err != nil {
				continue
			}
			p.IsSystem = (isSysInt == 1)
			p.CreatedAt = createdAt

			// Получаем до 4 превью-обложек треков для красивой сетки плейлиста
			thumbRows, err := db.DB.Query(
				"SELECT thumbnail_url FROM playlist_tracks WHERE playlist_id = ? AND thumbnail_url != '' ORDER BY added_at DESC LIMIT 4",
				p.ID,
			)
			if err == nil {
				p.PreviewThumbnails = make([]string, 0, 4)
				for thumbRows.Next() {
					var thumb string
					if err := thumbRows.Scan(&thumb); err == nil && thumb != "" {
						p.PreviewThumbnails = append(p.PreviewThumbnails, thumb)
					}
				}
				thumbRows.Close()
			}

			playlists = append(playlists, p)
		}

		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(map[string]interface{}{
			"playlists": playlists,
		})

	case http.MethodPost:
		// Создание нового плейлиста
		var req models.CreatePlaylistRequest
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			sendJSONError(w, "Некорректное тело запроса", http.StatusBadRequest)
			return
		}
		req.Title = strings.TrimSpace(req.Title)
		if req.Title == "" {
			sendJSONError(w, "Название плейлиста не может быть пустым", http.StatusBadRequest)
			return
		}

		newID := uuid.New().String()
		now := time.Now().Format("2006-01-02 15:04:05")
		_, err := db.DB.Exec(
			"INSERT INTO playlists (id, user_id, title, description, is_system, created_at) VALUES (?, ?, ?, ?, 0, ?)",
			newID, userID, req.Title, req.Description, now,
		)
		if err != nil {
			sendJSONError(w, "Ошибка сохранения плейлиста: "+err.Error(), http.StatusInternalServerError)
			return
		}

		p := models.Playlist{
			ID:                newID,
			UserID:            userID,
			Title:             req.Title,
			Description:       req.Description,
			IsSystem:          false,
			TrackCount:        0,
			PreviewThumbnails: []string{},
			CreatedAt:         now,
		}

		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusCreated)
		json.NewEncoder(w).Encode(p)

	default:
		sendJSONError(w, "Метод не поддерживается", http.StatusMethodNotAllowed)
	}
}

// PlaylistDetailHandler обрабатывает операции над конкретным плейлистом:
// GET /playlists/{id}
// DELETE /playlists/{id}
// POST /playlists/{id}/tracks
// DELETE /playlists/{id}/tracks/{track_id}
func PlaylistDetailHandler(w http.ResponseWriter, r *http.Request) {
	userID, err := ExtractUserID(r)
	if err != nil {
		sendJSONError(w, err.Error(), http.StatusUnauthorized)
		return
	}

	path := strings.TrimPrefix(r.URL.Path, "/playlists/")
	parts := strings.Split(path, "/")
	if len(parts) == 0 || parts[0] == "" {
		sendJSONError(w, "Не указан идентификатор плейлиста", http.StatusBadRequest)
		return
	}

	playlistID := parts[0]

	// Проверяем принадлежность плейлиста пользователю
	var playlist models.Playlist
	var isSysInt int
	var createdAt string
	err = db.DB.QueryRow(
		"SELECT id, user_id, title, description, is_system, created_at FROM playlists WHERE id = ? AND user_id = ?",
		playlistID, userID,
	).Scan(&playlist.ID, &playlist.UserID, &playlist.Title, &playlist.Description, &isSysInt, &createdAt)
	if err == sql.ErrNoRows {
		sendJSONError(w, "Плейлист не найден", http.StatusNotFound)
		return
	} else if err != nil {
		sendJSONError(w, "Ошибка БД: "+err.Error(), http.StatusInternalServerError)
		return
	}
	playlist.IsSystem = (isSysInt == 1)
	playlist.CreatedAt = createdAt

	// Ветка /playlists/{id}/tracks...
	if len(parts) >= 2 && parts[1] == "tracks" {
		switch r.Method {
		case http.MethodPost:
			// Добавление трека в плейлист
			var req models.AddTrackRequest
			if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
				sendJSONError(w, "Некорректное тело запроса", http.StatusBadRequest)
				return
			}
			track := req.Track
			if track.ID == "" {
				track.ID = track.VideoID
			}
			if track.ID == "" {
				sendJSONError(w, "Отсутствует ID трека", http.StatusBadRequest)
				return
			}

			trackID := track.ID
			ptID := uuid.New().String()
			trackTitle := track.Title
			artist := track.Artist
			if artist == "" && len(track.Artists) > 0 {
				artist = track.Artists[0].Name
			}
			album := ""
			if track.Album != nil {
				album = track.Album.Name
			}
			thumbURL := track.ThumbnailURL
			if thumbURL == "" && len(track.Thumbnails) > 0 {
				thumbURL = track.Thumbnails[len(track.Thumbnails)-1].URL
			}
			source := track.Source
			if source == "" {
				if strings.HasPrefix(trackID, "sc_") {
					source = "soundcloud"
				} else {
					source = "youtube"
				}
			}

			videoID := track.VideoID
			if videoID == "" {
				videoID = trackID
			}

			_, err = db.DB.Exec(
				`INSERT INTO playlist_tracks (id, playlist_id, track_id, track_title, artist, album, thumbnail_url, duration_seconds, youtube_id, source, added_at)
				 VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
				 ON CONFLICT(playlist_id, track_id) DO NOTHING`,
				ptID, playlistID, trackID, trackTitle, artist, album, thumbURL, track.DurationSeconds, videoID, source,
			)
			if err != nil {
				sendJSONError(w, "Ошибка добавления трека: "+err.Error(), http.StatusInternalServerError)
				return
			}

			w.Header().Set("Content-Type", "application/json")
			json.NewEncoder(w).Encode(map[string]interface{}{
				"status":      "ok",
				"playlist_id": playlistID,
				"track_id":    trackID,
			})
			return

		case http.MethodDelete:
			// Удаление трека из плейлиста
			if len(parts) < 3 || parts[2] == "" {
				sendJSONError(w, "Не указан track_id для удаления", http.StatusBadRequest)
				return
			}
			trackID := parts[2]
			_, err = db.DB.Exec(
				"DELETE FROM playlist_tracks WHERE playlist_id = ? AND track_id = ?",
				playlistID, trackID,
			)
			if err != nil {
				sendJSONError(w, "Ошибка удаления трека: "+err.Error(), http.StatusInternalServerError)
				return
			}

			w.Header().Set("Content-Type", "application/json")
			json.NewEncoder(w).Encode(map[string]interface{}{
				"status":      "ok",
				"playlist_id": playlistID,
				"track_id":    trackID,
			})
			return

		default:
			sendJSONError(w, "Метод не поддерживается", http.StatusMethodNotAllowed)
			return
		}
	}

	// Ветка /playlists/{id}
	switch r.Method {
	case http.MethodGet:
		// Получение деталей плейлиста и всех треков в нем
		rows, err := db.DB.Query(
			`SELECT pt.id, pt.playlist_id, pt.track_id, pt.track_title, pt.artist, pt.album,
			        pt.thumbnail_url, pt.duration_seconds, pt.youtube_id, pt.source, pt.added_at
			 FROM playlist_tracks pt
			 WHERE pt.playlist_id = ?
			 ORDER BY pt.added_at DESC`,
			playlistID,
		)
		if err != nil {
			sendJSONError(w, "Ошибка получения треков: "+err.Error(), http.StatusInternalServerError)
			return
		}
		defer rows.Close()

		tracks := make([]models.PlaylistTrack, 0)
		thumbnails := make([]string, 0, 4)
		for rows.Next() {
			var t models.PlaylistTrack
			if err := rows.Scan(
				&t.ID, &t.PlaylistID, &t.TrackID, &t.TrackTitle, &t.Artist, &t.Album,
				&t.ThumbnailURL, &t.DurationSeconds, &t.YoutubeID, &t.Source, &t.AddedAt,
			); err == nil {
				if t.YoutubeID == "" {
					t.YoutubeID = t.TrackID
				}
				t.IsLiked = true // трек в плейлисте пользователя
				tracks = append(tracks, t)
				if len(thumbnails) < 4 && t.ThumbnailURL != "" {
					thumbnails = append(thumbnails, t.ThumbnailURL)
				}
			}
		}

		playlist.TrackCount = len(tracks)
		playlist.PreviewThumbnails = thumbnails

		resp := models.PlaylistDetail{
			Playlist: playlist,
			Tracks:   tracks,
		}

		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(resp)

	case http.MethodDelete:
		// Запрет удаления системного плейлиста «Понравившиеся треки»
		if playlist.IsSystem {
			sendJSONError(w, "Нельзя удалить системный плейлист «Понравившиеся треки»", http.StatusBadRequest)
			return
		}

		_, _ = db.DB.Exec("DELETE FROM playlist_tracks WHERE playlist_id = ?", playlistID)
		_, err = db.DB.Exec("DELETE FROM playlists WHERE id = ? AND user_id = ?", playlistID, userID)
		if err != nil {
			sendJSONError(w, "Ошибка удаления плейлиста: "+err.Error(), http.StatusInternalServerError)
			return
		}

		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(map[string]interface{}{
			"status": "deleted",
			"id":     playlistID,
		})

	default:
		sendJSONError(w, "Метод не поддерживается", http.StatusMethodNotAllowed)
	}
}

// ToggleLikeHandler обрабатывает POST /music/like — добавление/удаление из «Понравившиеся треки»
func ToggleLikeHandler(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		sendJSONError(w, "Метод не поддерживается", http.StatusMethodNotAllowed)
		return
	}

	userID, err := ExtractUserID(r)
	if err != nil {
		sendJSONError(w, err.Error(), http.StatusUnauthorized)
		return
	}

	favPlaylistID, err := EnsureFavoritesPlaylist(userID)
	if err != nil {
		sendJSONError(w, "Ошибка получения системного плейлиста: "+err.Error(), http.StatusInternalServerError)
		return
	}

	var req models.ToggleLikeRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		sendJSONError(w, "Некорректное тело запроса", http.StatusBadRequest)
		return
	}

	track := req.Track
	if track.ID == "" {
		track.ID = track.VideoID
	}
	if track.ID == "" {
		sendJSONError(w, "Отсутствует ID трека", http.StatusBadRequest)
		return
	}

	trackID := track.ID

	// Проверяем, есть ли трек уже в "Понравившихся"
	var existingID string
	err = db.DB.QueryRow(
		"SELECT id FROM playlist_tracks WHERE playlist_id = ? AND track_id = ?",
		favPlaylistID, trackID,
	).Scan(&existingID)

	if err == nil {
		// Трек уже есть в понравившихся -> удаляем (пользователь убрал сердечко)
		_, delErr := db.DB.Exec(
			"DELETE FROM playlist_tracks WHERE playlist_id = ? AND track_id = ?",
			favPlaylistID, trackID,
		)
		if delErr != nil {
			sendJSONError(w, "Ошибка удаления из избранного: "+delErr.Error(), http.StatusInternalServerError)
			return
		}

		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(models.ToggleLikeResponse{
			IsLiked: false,
			TrackID: trackID,
		})
		return
	}

	// Трека нет -> добавляем в «Понравившиеся треки»
	artist := track.Artist
	if artist == "" && len(track.Artists) > 0 {
		artist = track.Artists[0].Name
	}
	album := ""
	if track.Album != nil {
		album = track.Album.Name
	}
	thumbURL := track.ThumbnailURL
	if thumbURL == "" && len(track.Thumbnails) > 0 {
		thumbURL = track.Thumbnails[len(track.Thumbnails)-1].URL
	}
	source := track.Source
	if source == "" {
		if strings.HasPrefix(trackID, "sc_") {
			source = "soundcloud"
		} else {
			source = "youtube"
		}
	}

	videoID := track.VideoID
	if videoID == "" {
		videoID = trackID
	}

	ptID := uuid.New().String()
	_, insErr := db.DB.Exec(
		`INSERT INTO playlist_tracks (id, playlist_id, track_id, track_title, artist, album, thumbnail_url, duration_seconds, youtube_id, source, added_at)
		 VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
		 ON CONFLICT(playlist_id, track_id) DO NOTHING`,
		ptID, favPlaylistID, trackID, track.Title, artist, album, thumbURL, track.DurationSeconds, videoID, source,
	)
	if insErr != nil {
		sendJSONError(w, "Ошибка добавления в избранное: "+insErr.Error(), http.StatusInternalServerError)
		return
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(models.ToggleLikeResponse{
		IsLiked: true,
		TrackID: trackID,
	})
}

// GetLikedTrackIDsHandler обрабатывает GET /music/likes — возвращает массив track_id для быстрого O(1) поиска на клиенте
func GetLikedTrackIDsHandler(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		sendJSONError(w, "Метод не поддерживается", http.StatusMethodNotAllowed)
		return
	}

	userID, err := ExtractUserID(r)
	if err != nil {
		sendJSONError(w, err.Error(), http.StatusUnauthorized)
		return
	}

	favPlaylistID, err := EnsureFavoritesPlaylist(userID)
	if err != nil {
		sendJSONError(w, "Ошибка получения системного плейлиста: "+err.Error(), http.StatusInternalServerError)
		return
	}

	rows, err := db.DB.Query(
		"SELECT track_id FROM playlist_tracks WHERE playlist_id = ?",
		favPlaylistID,
	)
	if err != nil {
		sendJSONError(w, "Ошибка базы данных: "+err.Error(), http.StatusInternalServerError)
		return
	}
	defer rows.Close()

	likedIDs := make([]string, 0)
	for rows.Next() {
		var tid string
		if err := rows.Scan(&tid); err == nil && tid != "" {
			likedIDs = append(likedIDs, tid)
		}
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]interface{}{
		"liked_track_ids": likedIDs,
	})
}
