package handlers

import (
	"database/sql"
	"encoding/json"
	"fmt"
	"net/http"
	"os"
	"regexp"
	"strings"
	"time"

	"musicmatch-backend/db"
	"musicmatch-backend/models"

	"github.com/golang-jwt/jwt/v5"
	"github.com/google/uuid"
	"golang.org/x/crypto/bcrypt"
)

// AllowedOriginPatterns defines the strict CORS whitelist for web & WS
var AllowedOriginPatterns = []*regexp.Regexp{
	regexp.MustCompile(`^https://musicmatch\.gribocekgrib810\.workers\.dev$`),
	regexp.MustCompile(`^http://localhost(:[0-9]+)?$`),
	regexp.MustCompile(`^http://127\.0\.0\.1(:[0-9]+)?$`),
}

func IsOriginAllowed(origin string) bool {
	if origin == "" {
		return false
	}
	custom := os.Getenv("ALLOWED_ORIGIN")
	if custom != "" && (custom == "*" || custom == origin) {
		return true
	}
	for _, pattern := range AllowedOriginPatterns {
		if pattern.MatchString(origin) {
			return true
		}
	}
	return false
}

func getJWTSecret() []byte {
	if secret := os.Getenv("JWT_SECRET"); secret != "" {
		return []byte(secret)
	}
	return []byte("musicmatch-super-secret-key-change-in-production")
}

var jwtSecret = getJWTSecret()

// Вспомогательная функция для возврата JSON ошибок
func sendJSONError(w http.ResponseWriter, message string, statusCode int) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(statusCode)
	json.NewEncoder(w).Encode(map[string]string{
		"detail": message,
	})
}

// Создание JWT токена (срок действия 24 часа для минимизации рисков компрометации)
func createToken(userID, email string) (string, error) {
	claims := jwt.MapClaims{
		"sub":   userID,
		"email": email,
		"exp":   time.Now().Add(24 * time.Hour).Unix(),
	}
	token := jwt.NewWithClaims(jwt.SigningMethodHS256, claims)
	return token.SignedString(jwtSecret)
}

// Проверка JWT токена
func VerifyToken(tokenString string) (jwt.MapClaims, error) {
	token, err := jwt.Parse(tokenString, func(t *jwt.Token) (interface{}, error) {
		if _, ok := t.Method.(*jwt.SigningMethodHMAC); !ok {
			return nil, fmt.Errorf("unexpected signing method: %v", t.Header["alg"])
		}
		return jwtSecret, nil
	})
	if err != nil || !token.Valid {
		return nil, err
	}
	if claims, ok := token.Claims.(jwt.MapClaims); ok {
		return claims, nil
	}
	return nil, jwt.ErrSignatureInvalid
}

// Регистрация: POST /auth/register
func RegisterHandler(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		sendJSONError(w, "Метод не поддерживается", http.StatusMethodNotAllowed)
		return
	}

	var req models.RegisterRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		sendJSONError(w, "Неверный JSON запрос", http.StatusBadRequest)
		return
	}

	req.Email = strings.TrimSpace(strings.ToLower(req.Email))
	req.Username = strings.TrimPrefix(strings.TrimSpace(req.Username), "@")

	if req.Email == "" || req.Username == "" {
		sendJSONError(w, "Email и юзернейм обязательны", http.StatusBadRequest)
		return
	}

	// Валидация юзернейма: 3-20 символов, только латинские буквы, цифры и подчеркивание
	usernameRegex := regexp.MustCompile(`^[a-zA-Z0-9_]{3,20}$`)
	if !usernameRegex.MatchString(req.Username) {
		sendJSONError(w, "Юзернейм должен быть от 3 до 20 символов (только латинские буквы, цифры и _)", http.StatusBadRequest)
		return
	}

	if len(req.Password) < 6 {
		sendJSONError(w, "Пароль должен быть не менее 6 символов", http.StatusBadRequest)
		return
	}

	// Проверка уникальности email и username (регистронезависимо)
	var existingID string
	err := db.DB.QueryRow("SELECT id FROM users WHERE LOWER(email) = LOWER(?) LIMIT 1", req.Email).Scan(&existingID)
	if err == nil {
		sendJSONError(w, "Этот email уже зарегистрирован", http.StatusBadRequest)
		return
	}
	err = db.DB.QueryRow("SELECT id FROM users WHERE LOWER(username) = LOWER(?) LIMIT 1", req.Username).Scan(&existingID)
	if err == nil {
		sendJSONError(w, "Юзернейм @"+req.Username+" уже занят", http.StatusBadRequest)
		return
	}

	// Хеширование пароля
	hash, err := bcrypt.GenerateFromPassword([]byte(req.Password), bcrypt.DefaultCost)
	if err != nil {
		sendJSONError(w, "Ошибка хеширования пароля", http.StatusInternalServerError)
		return
	}

	userID := uuid.New().String()
	now := time.Now()

	_, err = db.DB.Exec(
		"INSERT INTO users (id, email, username, hashed_password, public_key, created_at) VALUES (?, ?, ?, ?, ?, ?)",
		userID, req.Email, req.Username, string(hash), req.PublicKey, now,
	)
	if err != nil {
		sendJSONError(w, "Ошибка сохранения пользователя", http.StatusInternalServerError)
		return
	}

	token, err := createToken(userID, req.Email)
	if err != nil {
		sendJSONError(w, "Ошибка генерации токена", http.StatusInternalServerError)
		return
	}

	resp := models.AuthResponse{
		AccessToken: token,
		TokenType:   "bearer",
		UserID:      userID,
		Username:    req.Username,
		Email:       req.Email,
	}

	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusOK)
	json.NewEncoder(w).Encode(resp)
}

// Вход: POST /auth/login (поддерживает вход по Email или @Username)
func LoginHandler(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		sendJSONError(w, "Метод не поддерживается", http.StatusMethodNotAllowed)
		return
	}

	var req models.LoginRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		sendJSONError(w, "Неверный JSON запрос", http.StatusBadRequest)
		return
	}

	identifier := strings.TrimPrefix(strings.TrimSpace(req.Email), "@")

	var user models.User
	err := db.DB.QueryRow(
		"SELECT id, email, username, hashed_password FROM users WHERE LOWER(email) = LOWER(?) OR LOWER(username) = LOWER(?) LIMIT 1",
		identifier, identifier,
	).Scan(&user.ID, &user.Email, &user.Username, &user.HashedPassword)

	if err == sql.ErrNoRows {
		sendJSONError(w, "Неверный логин или пароль", http.StatusUnauthorized)
		return
	} else if err != nil {
		sendJSONError(w, "Ошибка базы данных", http.StatusInternalServerError)
		return
	}

	// Проверка пароля
	if err := bcrypt.CompareHashAndPassword([]byte(user.HashedPassword), []byte(req.Password)); err != nil {
		sendJSONError(w, "Неверный логин или пароль", http.StatusUnauthorized)
		return
	}

	token, err := createToken(user.ID, user.Email)
	if err != nil {
		sendJSONError(w, "Ошибка генерации токена", http.StatusInternalServerError)
		return
	}

	resp := models.AuthResponse{
		AccessToken: token,
		TokenType:   "bearer",
		UserID:      user.ID,
		Username:    user.Username,
		Email:       user.Email,
	}

	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusOK)
	json.NewEncoder(w).Encode(resp)
}

// Получить себя: GET /auth/me
func MeHandler(w http.ResponseWriter, r *http.Request) {
	tokenStr := r.URL.Query().Get("token")
	if tokenStr == "" {
		authHeader := r.Header.Get("Authorization")
		if strings.HasPrefix(authHeader, "Bearer ") {
			tokenStr = strings.TrimPrefix(authHeader, "Bearer ")
		}
	}

	if tokenStr == "" {
		sendJSONError(w, "Токен отсутствует", http.StatusUnauthorized)
		return
	}

	claims, err := VerifyToken(tokenStr)
	if err != nil {
		sendJSONError(w, "Невалидный токен", http.StatusUnauthorized)
		return
	}

	userID, _ := claims["sub"].(string)

	var user models.User
	err = db.DB.QueryRow(
		"SELECT id, email, username FROM users WHERE id = ? LIMIT 1",
		userID,
	).Scan(&user.ID, &user.Email, &user.Username)

	if err != nil {
		sendJSONError(w, "Пользователь не найден", http.StatusNotFound)
		return
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]string{
		"user_id":  user.ID,
		"username": user.Username,
		"email":    user.Email,
	})
}
