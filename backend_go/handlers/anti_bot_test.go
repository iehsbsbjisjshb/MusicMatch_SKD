package handlers

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"musicmatch-backend/middleware"
	"musicmatch-backend/models"
)

func TestAntiBot_DisposableEmailBlocked(t *testing.T) {
	disposableEmails := []string{
		"bot@mailinator.com",
		"spam@tempmail.com",
		"fake@10minutemail.com",
		"user@guerrillamail.com",
		"test@yopmail.com",
		"random@trashmail.com",
	}

	for _, email := range disposableEmails {
		_, _, err := ValidateAndNormalizeEmail(email)
		if err == nil {
			t.Errorf("Ожидалась блокировка одноразового email %s, но валидация прошла успешно", email)
		}
	}

	validEmails := []string{
		"realuser@gmail.com",
		"test@yandex.ru",
		"developer@mail.ru",
		"hello@outlook.com",
	}

	for _, email := range validEmails {
		_, _, err := ValidateAndNormalizeEmail(email)
		if err != nil {
			t.Errorf("Легитимный email %s был ошибочно заблокирован: %v", email, err)
		}
	}
}

func TestAntiBot_EmailNormalization(t *testing.T) {
	cases := []struct {
		input    string
		expected string
	}{
		{"john.doe@gmail.com", "johndoe@gmail.com"},
		{"j.o.h.n.d.o.e@gmail.com", "johndoe@gmail.com"},
		{"johndoe+bot1@gmail.com", "johndoe@gmail.com"},
		{"john.doe+spam99@googlemail.com", "johndoe@gmail.com"},
		{"user+test@yandex.ru", "user@yandex.ru"},
	}

	for _, c := range cases {
		norm, _, err := ValidateAndNormalizeEmail(c.input)
		if err != nil {
			t.Fatalf("Ошибка валидации %s: %v", c.input, err)
		}
		if norm != c.expected {
			t.Errorf("Для %s ожидалось %s, получено %s", c.input, c.expected, norm)
		}
	}
}

func TestAntiBot_HoneypotTriggered(t *testing.T) {
	botReq1 := models.RegisterRequest{
		Email:    "bot@gmail.com",
		Username: "botuser",
		Password: "password123",
		Website:  "http://spam-link.com",
	}
	if !IsBotTrapTriggered(botReq1) {
		t.Errorf("Ожидалось срабатывание honeypot для Website")
	}

	botReq2 := models.RegisterRequest{
		Email:    "bot@gmail.com",
		Username: "botuser",
		Password: "password123",
		BotTrap:  "some_bot_input",
	}
	if !IsBotTrapTriggered(botReq2) {
		t.Errorf("Ожидалось срабатывание honeypot для BotTrap")
	}

	humanReq := models.RegisterRequest{
		Email:    "human@gmail.com",
		Username: "humanuser",
		Password: "password123",
	}
	if IsBotTrapTriggered(humanReq) {
		t.Errorf("Honeypot ложно сработал на легитимном пользователе")
	}
}

func TestAntiBot_CredentialsValidation(t *testing.T) {
	// 1. Исключительно числовой юзернейм
	if err := ValidateRegistrationCredentials("12345678", "password123"); err == nil {
		t.Errorf("Ожидалась ошибка для чисто числового юзернейма")
	}

	// 2. Слишком короткий юзернейм
	if err := ValidateRegistrationCredentials("ab", "password123"); err == nil {
		t.Errorf("Ожидалась ошибка для короткого юзернейма")
	}

	// 3. Пароль совпадает с логином
	if err := ValidateRegistrationCredentials("cool_user", "cool_user"); err == nil {
		t.Errorf("Ожидалась ошибка, когда пароль совпадает с логином")
	}

	// 4. Слишком короткий пароль
	if err := ValidateRegistrationCredentials("cool_user", "12345"); err == nil {
		t.Errorf("Ожидалась ошибка для короткого пароля (< 6 символов)")
	}

	// 5. Корректные данные
	if err := ValidateRegistrationCredentials("valid_user_99", "strongPassword123!"); err != nil {
		t.Errorf("Корректные данные были ошибочно отклонены: %v", err)
	}
}

func TestAntiBot_RegistrationRateLimit(t *testing.T) {
	// Лимитер: емкость 3, медленное пополнение
	regLimiter := middleware.NewIPRateLimiter(1.0/300.0, 3.0)

	handler := regLimiter.CustomLimit("Лимит превышен", 300, func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusOK)
		w.Write([]byte(`{"status":"ok"}`))
	})

	for i := 1; i <= 3; i++ {
		req := httptest.NewRequest(http.MethodPost, "/auth/register", nil)
		req.RemoteAddr = "198.51.100.55:12345"
		w := httptest.NewRecorder()
		handler(w, req)

		if w.Code != http.StatusOK {
			t.Fatalf("Запрос %d должен быть успешен, но вернул %d", i, w.Code)
		}
	}

	// 4-я попытка должна быть заблокирована лимитером
	req := httptest.NewRequest(http.MethodPost, "/auth/register", nil)
	req.RemoteAddr = "198.51.100.55:12345"
	w := httptest.NewRecorder()
	handler(w, req)

	if w.Code != http.StatusTooManyRequests {
		t.Fatalf("4-я попытка должна вернуть 429 Too Many Requests, но вернула %d", w.Code)
	}

	var resp map[string]string
	json.NewDecoder(w.Body).Decode(&resp)
	if resp["detail"] != "Лимит превышен" {
		t.Errorf("Ожидалось сообщение 'Лимит превышен', получено '%s'", resp["detail"])
	}
}

func TestAntiBot_HoneypotRejectionInHandler(t *testing.T) {
	body := models.RegisterRequest{
		Email:    "bot@gmail.com",
		Username: "botuser",
		Password: "password123",
		Website:  "http://auto-fill.com",
	}
	raw, _ := json.Marshal(body)

	req := httptest.NewRequest(http.MethodPost, "/auth/register", bytes.NewReader(raw))
	w := httptest.NewRecorder()

	RegisterHandler(w, req)

	if w.Code != http.StatusBadRequest {
		t.Fatalf("Ожидался код 400 Bad Request, получено %d", w.Code)
	}

	var resp map[string]string
	json.NewDecoder(w.Body).Decode(&resp)
	if resp["detail"] != "Регистрация отклонена автоматической системой антиспам защиты" {
		t.Errorf("Неожиданный ответ: %s", resp["detail"])
	}
}
