package models

import (
	"encoding/json"
	"time"
)

// User представляет пользователя в БД
type User struct {
	ID             string    `json:"id"`
	Email          string    `json:"email"`
	Username       string    `json:"username"`
	DisplayName    string    `json:"display_name"`
	AvatarURL      string    `json:"avatar_url"`
	Bio            string    `json:"bio"`
	HashedPassword string    `json:"-"`
	PublicKey      string    `json:"public_key"`
	CreatedAt      time.Time `json:"created_at"`
}

// Запросы и ответы авторизации
type RegisterRequest struct {
	Email       string `json:"email"`
	Username    string `json:"username"`
	DisplayName string `json:"display_name,omitempty"`
	Password    string `json:"password"`
	PublicKey   string `json:"public_key"`
	Website     string `json:"website,omitempty"`  // Honeypot ловушка для ботов
	BotTrap     string `json:"bot_trap,omitempty"` // Дополнительная ловушка
}

type LoginRequest struct {
	Email    string `json:"email"`
	Password string `json:"password"`
}

type AuthResponse struct {
	AccessToken string `json:"access_token"`
	TokenType   string `json:"token_type"`
	UserID      string `json:"user_id"`
	Username    string `json:"username"`
	DisplayName string `json:"display_name"`
	AvatarURL   string `json:"avatar_url"`
	Bio         string `json:"bio"`
	Email       string `json:"email"`
}

type UpdateProfileRequest struct {
	DisplayName string `json:"display_name"`
	AvatarURL   string `json:"avatar_url"`
	Bio         string `json:"bio"`
}

// Сообщения чата
type WSMessage struct {
	Type      string `json:"type"`                // message, typing, ping, pong, ack, error
	ID        string `json:"id,omitempty"`        // id сообщения
	To        string `json:"to,omitempty"`        // получатель
	From      string `json:"from,omitempty"`      // отправитель
	Payload   string `json:"payload,omitempty"`   // зашифрованный E2E блоб или текст
	Timestamp string `json:"timestamp,omitempty"` // время ISO8601
	Status    string `json:"status,omitempty"`    // delivered, pending
	IsTyping  bool   `json:"is_typing,omitempty"` // статус набора текста
	Detail    string `json:"detail,omitempty"`    // детали ошибки
}

// Модели музыки
type TrackThumbnail struct {
	URL    string `json:"url"`
	Width  int    `json:"width"`
	Height int    `json:"height"`
}

type TrackArtist struct {
	Name string `json:"name"`
	ID   string `json:"id,omitempty"`
}

type TrackAlbum struct {
	Name string `json:"name"`
	ID   string `json:"id,omitempty"`
}

func (a *TrackAlbum) UnmarshalJSON(data []byte) error {
	if string(data) == "null" {
		return nil
	}
	var str string
	if err := json.Unmarshal(data, &str); err == nil {
		a.Name = str
		return nil
	}
	type Alias TrackAlbum
	var obj Alias
	if err := json.Unmarshal(data, &obj); err == nil {
		*a = TrackAlbum(obj)
		return nil
	}
	return nil
}

type Track struct {
	ID              string           `json:"id"`
	Title           string           `json:"title"`
	Artists         []TrackArtist    `json:"artists"`
	Artist          string           `json:"artist"`
	Album           *TrackAlbum      `json:"album,omitempty"`
	Thumbnails      []TrackThumbnail `json:"thumbnails"`
	ThumbnailURL    string           `json:"thumbnailUrl"`
	VideoID         string           `json:"videoId"`
	DurationSeconds int              `json:"duration_seconds"`
	Genres          []string         `json:"genres"`
	Source          string           `json:"source,omitempty"` // "youtube" или "soundcloud"
}

// Модели матчинга
type UserMusicProfile struct {
	UserID  string   `json:"user_id"`
	Genres  []string `json:"genres"`
	Artists []string `json:"artists"`
	Tracks  []string `json:"tracks"`
}

// Модели плейлистов и лайков
type Playlist struct {
	ID                string   `json:"id"`
	UserID            string   `json:"user_id"`
	Title             string   `json:"title"`
	Description       string   `json:"description,omitempty"`
	IsSystem          bool     `json:"is_system"`
	TrackCount        int      `json:"track_count"`
	PreviewThumbnails []string `json:"preview_thumbnails"`
	CreatedAt         string   `json:"created_at"`
}

type PlaylistDetail struct {
	Playlist
	Tracks []PlaylistTrack `json:"tracks"`
}

type PlaylistTrack struct {
	ID              string `json:"id"`
	PlaylistID      string `json:"playlist_id"`
	TrackID         string `json:"track_id"`
	TrackTitle      string `json:"title"`
	Artist          string `json:"artist"`
	Album           string `json:"album,omitempty"`
	ThumbnailURL    string `json:"thumbnailUrl,omitempty"`
	DurationSeconds int    `json:"duration_seconds"`
	YoutubeID       string `json:"videoId"`
	Source          string `json:"source"`
	AddedAt         string `json:"added_at"`
	IsLiked         bool   `json:"is_liked"`
}

type CreatePlaylistRequest struct {
	Title       string `json:"title"`
	Description string `json:"description,omitempty"`
}

type AddTrackRequest struct {
	Track Track `json:"track"`
}

type ToggleLikeRequest struct {
	Track Track `json:"track"`
}

type ToggleLikeResponse struct {
	IsLiked bool   `json:"is_liked"`
	TrackID string `json:"track_id"`
}

