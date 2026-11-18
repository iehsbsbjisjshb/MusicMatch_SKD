package handlers

import (
	"fmt"
	"net/mail"
	"regexp"
	"strings"

	"musicmatch-backend/models"
)

// Черный список популярных сервисов временной и одноразовой почты (disposable emails)
var disposableEmailDomains = map[string]struct{}{
	"10minutemail.com":       {},
	"10minutemail.net":       {},
	"airmail.news":           {},
	"armyspy.com":            {},
	"burnermail.io":          {},
	"crazymailing.com":       {},
	"cuvox.de":               {},
	"dayrep.com":             {},
	"disposablemail.com":     {},
	"dispostable.com":        {},
	"dropmail.me":            {},
	"emailondeck.com":        {},
	"fakeinbox.com":          {},
	"fleckens.hu":            {},
	"generator.email":        {},
	"getairmail.com":         {},
	"getnada.com":            {},
	"guerrillamail.biz":      {},
	"guerrillamail.com":      {},
	"guerrillamail.de":       {},
	"guerrillamail.net":      {},
	"guerrillamail.org":      {},
	"guerrillamailblock.com": {},
	"gustr.com":              {},
	"inboxkitten.com":        {},
	"internxt.com":           {},
	"jourrapide.com":         {},
	"mailinator.com":         {},
	"mailinator2.com":        {},
	"minutemail.com":         {},
	"mohmal.com":             {},
	"mytemp.email":           {},
	"nada.ltd":               {},
	"pokemail.net":           {},
	"rhyta.com":              {},
	"sharklasers.com":        {},
	"spam4.me":               {},
	"spambog.com":            {},
	"superrito.com":          {},
	"teleworm.us":            {},
	"temp-mail.org":          {},
	"tempail.com":            {},
	"tempmail.com":           {},
	"tempmail.net":           {},
	"tempmailo.com":          {},
	"throwawaymail.com":      {},
	"trashmail.com":          {},
	"trashmail.net":          {},
	"yopmail.com":            {},
	"yopmail.fr":             {},
	"yopmail.net":            {},
}

var emailRegex = regexp.MustCompile(`^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$`)

// ValidateAndNormalizeEmail проверяет формат email, отсекает временные домены и нормализует алиасы
func ValidateAndNormalizeEmail(email string) (normalized string, rawClean string, err error) {
	clean := strings.TrimSpace(strings.ToLower(email))
	if clean == "" {
		return "", "", fmt.Errorf("email обязателен для заполнения")
	}

	if len(clean) > 100 {
		return "", "", fmt.Errorf("email слишком длинный (максимум 100 символов)")
	}

	if !emailRegex.MatchString(clean) {
		return "", "", fmt.Errorf("некорректный формат email адреса")
	}

	// Валидация по стандарту RFC 5322
	_, parseErr := mail.ParseAddress(clean)
	if parseErr != nil {
		return "", "", fmt.Errorf("некорректный email адрес")
	}

	parts := strings.Split(clean, "@")
	if len(parts) != 2 {
		return "", "", fmt.Errorf("некорректный email адрес")
	}

	userPart := parts[0]
	domainPart := parts[1]

	// 1. Блокировка одноразовых почтовых сервисов (защита от накрутки ботами)
	if _, isDisposable := disposableEmailDomains[domainPart]; isDisposable {
		return "", "", fmt.Errorf("регистрация с временных почтовых сервисов (%s) запрещена", domainPart)
	}

	// 2. Нормализация для защиты от накрутки через email-алиасы (dot and plus tricks)
	normalizedUser := userPart
	if domainPart == "gmail.com" || domainPart == "googlemail.com" {
		normalizedUser = strings.ReplaceAll(normalizedUser, ".", "")
		if idx := strings.Index(normalizedUser, "+"); idx != -1 {
			normalizedUser = normalizedUser[:idx]
		}
		domainPart = "gmail.com"
	} else if domainPart == "yandex.ru" || domainPart == "yandex.com" || domainPart == "ya.ru" {
		if idx := strings.Index(normalizedUser, "+"); idx != -1 {
			normalizedUser = normalizedUser[:idx]
		}
	}

	if len(normalizedUser) < 2 {
		return "", "", fmt.Errorf("слишком короткое имя почтового ящика")
	}

	normEmail := normalizedUser + "@" + domainPart
	return normEmail, clean, nil
}

// ValidateRegistrationCredentials проверяет юзернейм и пароль на соответствие требованиям и паттернам ботов
func ValidateRegistrationCredentials(username, password string) error {
	trimmedUser := strings.TrimSpace(username)
	if len(trimmedUser) < 3 || len(trimmedUser) > 20 {
		return fmt.Errorf("юзернейм должен содержать от 3 до 20 символов")
	}

	validUser := regexp.MustCompile(`^[a-zA-Z0-9_]{3,20}$`)
	if !validUser.MatchString(trimmedUser) {
		return fmt.Errorf("юзернейм может содержать только латинские буквы, цифры и символ _")
	}

	// Запрет логинов, состоящих исключительно из цифр (характерно для автогенераторов)
	onlyDigits := regexp.MustCompile(`^[0-9]+$`)
	if onlyDigits.MatchString(trimmedUser) {
		return fmt.Errorf("юзернейм должен содержать хотя бы одну букву")
	}

	if len(password) < 6 {
		return fmt.Errorf("пароль должен быть не менее 6 символов")
	}

	if len(password) > 72 {
		return fmt.Errorf("пароль не должен превышать 72 символа")
	}

	if strings.EqualFold(trimmedUser, password) {
		return fmt.Errorf("пароль не должен совпадать с юзернеймом")
	}

	return nil
}

// IsBotTrapTriggered проверяет, сработала ли honeypot-ловушка (заполнение скрытых полей ботом)
func IsBotTrapTriggered(req models.RegisterRequest) bool {
	return strings.TrimSpace(req.Website) != "" || strings.TrimSpace(req.BotTrap) != ""
}
