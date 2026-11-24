package models

import "time"

// User представляет пользователя в БД
type User struct {
	ID             string    `json:"id"`
	Email          string    `json:"email"`
	Username       string    `json:"username"`
	HashedPassword string    `json:"-"`
	PublicKey      string    `json:"public_key"`
	CreatedAt      time.Time `json:"created_at"`
}

// Запросы и ответы авторизации
type RegisterRequest struct {
	Email     string `json:"email"`
	Username  string `json:"username"`
	Password  string `json:"password"`
	PublicKey string `json:"public_key"`
	Website   string `json:"website,omitempty"`  // Honeypot ловушка для ботов
	BotTrap   string `json:"bot_trap,omitempty"` // Дополнительная ловушка
}

type LoginRequest struct {
	Email    string `json:"email"`
	Password string `json:"password"`
}

type AuthResponse struct {
	AccessToken          string `json:"access_token"`
	TokenType            string `json:"token_type"`
	UserID               string `json:"user_id"`
	Username             string `json:"username"`
	Email                string `json:"email"`
	PublicKey            string `json:"public_key,omitempty"`
	RequiresVerification bool   `json:"requires_verification,omitempty"`
	DisplayName          string `json:"display_name,omitempty"`
	Bio                  string `json:"bio,omitempty"`
	AvatarURL            string `json:"avatar_url,omitempty"`
	BannerURL            string `json:"banner_url,omitempty"`
	BannerGrad           int    `json:"banner_grad,omitempty"`
}

type VerifyEmailRequest struct {
	Email string `json:"email"`
	Code  string `json:"code"`
}

type ResendCodeRequest struct {
	Email   string `json:"email"`
	Purpose string `json:"purpose"` // "verify_email" | "reset_password"
}

type ForgotPasswordRequest struct {
	Email string `json:"email"`
}

type ResetPasswordRequest struct {
	Email       string `json:"email"`
	Code        string `json:"code"`
	NewPassword string `json:"new_password"`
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
	Source          string           `json:"source,omitempty"`     // "youtube" или "soundcloud"
	IsPreview       bool             `json:"is_preview,omitempty"` // true для 30-секундных превью SoundCloud GO+
}

// Модели матчинга
type UserMusicProfile struct {
	UserID       string   `json:"user_id"`
	DisplayName  string   `json:"display_name,omitempty"`
	Username     string   `json:"username,omitempty"`
	Age          int      `json:"age,omitempty"`
	Gender       string   `json:"gender,omitempty"`
	TargetGender string   `json:"target_gender,omitempty"`
	City         string   `json:"city,omitempty"`
	Bio          string   `json:"bio,omitempty"`
	Goal         string   `json:"goal,omitempty"`
	AvatarURL    string   `json:"avatar_url,omitempty"`
	BannerURL    string   `json:"banner_url,omitempty"`
	BannerGrad   int      `json:"banner_grad,omitempty"`
	Photos       []string `json:"photos,omitempty"`
	Genres       []string `json:"genres"`
	Artists      []string `json:"artists"`
	Tracks       []string `json:"tracks"`
	IsActive     bool     `json:"is_active"`
	HasProfile   bool     `json:"has_profile"`
}
