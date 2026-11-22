package handlers

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"regexp"
	"strings"
	"testing"

	"musicmatch-backend/db"
	"musicmatch-backend/models"
)

func TestEmailVerificationAndPasswordResetFlow(t *testing.T) {
	if err := db.InitDB(":memory:"); err != nil {
		t.Fatalf("failed to init in-memory db: %v", err)
	}
	t.Cleanup(func() {
		emailSenderOverride = nil
		if db.DB != nil {
			_ = db.DB.Close()
		}
	})

	var lastHTML string
	var sentCount int
	emailSenderOverride = func(toEmail, subject, htmlBody string) error {
		sentCount++
		lastHTML = htmlBody
		return nil
	}

	extractCode := func(html string) string {
		re := regexp.MustCompile(`>(\d{6})<`)
		m := re.FindStringSubmatch(html)
		if len(m) < 2 {
			t.Fatalf("expected 6-digit code in email html, got: %s", html)
		}
		return m[1]
	}

	// 1. Register -> requires verification, no token issued yet
	regBody := `{"email":"tester@gmail.com","username":"emailtester","password":"Password123!"}`
	regReq := httptest.NewRequest(http.MethodPost, "/auth/register", strings.NewReader(regBody))
	regRec := httptest.NewRecorder()
	RegisterHandler(regRec, regReq)

	if regRec.Code != http.StatusOK {
		t.Fatalf("expected 200 on register, got %d: %s", regRec.Code, regRec.Body.String())
	}
	var regResp models.AuthResponse
	if err := json.Unmarshal(regRec.Body.Bytes(), &regResp); err != nil {
		t.Fatalf("unmarshal regResp: %v", err)
	}
	if !regResp.RequiresVerification || regResp.AccessToken != "" {
		t.Fatalf("expected requires_verification=true and empty token, got %+v", regResp)
	}
	if sentCount != 1 {
		t.Fatalf("expected 1 verification email sent, got %d", sentCount)
	}
	verifyCode := extractCode(lastHTML)

	// 2. Login before verification -> 403 requires_verification
	loginBody := `{"email":"tester@gmail.com","password":"Password123!"}`
	loginReq := httptest.NewRequest(http.MethodPost, "/auth/login", strings.NewReader(loginBody))
	loginRec := httptest.NewRecorder()
	LoginHandler(loginRec, loginReq)
	if loginRec.Code != http.StatusForbidden {
		t.Fatalf("expected 403 before email verification, got %d: %s", loginRec.Code, loginRec.Body.String())
	}

	// 3. Wrong code -> 400
	badVerifyReq := httptest.NewRequest(http.MethodPost, "/auth/verify-email", strings.NewReader(`{"email":"tester@gmail.com","code":"000000"}`))
	if verifyCode == "000000" {
		badVerifyReq = httptest.NewRequest(http.MethodPost, "/auth/verify-email", strings.NewReader(`{"email":"tester@gmail.com","code":"111111"}`))
	}
	badVerifyRec := httptest.NewRecorder()
	VerifyEmailHandler(badVerifyRec, badVerifyReq)
	if badVerifyRec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for wrong code, got %d", badVerifyRec.Code)
	}

	// 4. Correct code -> 200 + JWT issued
	goodVerifyReq := httptest.NewRequest(http.MethodPost, "/auth/verify-email", strings.NewReader(`{"email":"tester@gmail.com","code":"`+verifyCode+`"}`))
	goodVerifyRec := httptest.NewRecorder()
	VerifyEmailHandler(goodVerifyRec, goodVerifyReq)
	if goodVerifyRec.Code != http.StatusOK {
		t.Fatalf("expected 200 on verify-email, got %d: %s", goodVerifyRec.Code, goodVerifyRec.Body.String())
	}
	var verifyResp models.AuthResponse
	if err := json.Unmarshal(goodVerifyRec.Body.Bytes(), &verifyResp); err != nil {
		t.Fatalf("unmarshal verifyResp: %v", err)
	}
	if verifyResp.AccessToken == "" {
		t.Fatalf("expected access_token after verification")
	}

	// 5. Login after verification -> 200 OK
	loginReq2 := httptest.NewRequest(http.MethodPost, "/auth/login", strings.NewReader(loginBody))
	loginRec2 := httptest.NewRecorder()
	LoginHandler(loginRec2, loginReq2)
	if loginRec2.Code != http.StatusOK {
		t.Fatalf("expected 200 login after verification, got %d: %s", loginRec2.Code, loginRec2.Body.String())
	}

	// 6. Forgot password -> sends reset code
	forgotReq := httptest.NewRequest(http.MethodPost, "/auth/forgot-password", strings.NewReader(`{"email":"tester@gmail.com"}`))
	forgotRec := httptest.NewRecorder()
	ForgotPasswordHandler(forgotRec, forgotReq)
	if forgotRec.Code != http.StatusOK {
		t.Fatalf("expected 200 on forgot-password, got %d: %s", forgotRec.Code, forgotRec.Body.String())
	}
	if sentCount != 2 {
		t.Fatalf("expected 2nd email for password reset, got %d", sentCount)
	}
	resetCode := extractCode(lastHTML)

	// 7. Reset password -> succeeds
	resetBody := `{"email":"tester@gmail.com","code":"` + resetCode + `","new_password":"NewPassword456!"}`
	resetReq := httptest.NewRequest(http.MethodPost, "/auth/reset-password", strings.NewReader(resetBody))
	resetRec := httptest.NewRecorder()
	ResetPasswordHandler(resetRec, resetReq)
	if resetRec.Code != http.StatusOK {
		t.Fatalf("expected 200 on reset-password, got %d: %s", resetRec.Code, resetRec.Body.String())
	}

	// 8. Old password fails, new password succeeds
	oldLoginReq := httptest.NewRequest(http.MethodPost, "/auth/login", strings.NewReader(loginBody))
	oldLoginRec := httptest.NewRecorder()
	LoginHandler(oldLoginRec, oldLoginReq)
	if oldLoginRec.Code != http.StatusUnauthorized {
		t.Fatalf("expected 401 with old password, got %d", oldLoginRec.Code)
	}

	newLoginReq := httptest.NewRequest(http.MethodPost, "/auth/login", strings.NewReader(`{"email":"tester@gmail.com","password":"NewPassword456!"}`))
	newLoginRec := httptest.NewRecorder()
	LoginHandler(newLoginRec, newLoginReq)
	if newLoginRec.Code != http.StatusOK {
		t.Fatalf("expected 200 with new password, got %d: %s", newLoginRec.Code, newLoginRec.Body.String())
	}

	// 9. Temporary bypass when Resend domain is not verified yet
	emailSenderOverride = func(toEmail, subject, htmlBody string) error {
		return errResendDomainNotVerified
	}
	bypassReq := httptest.NewRequest(http.MethodPost, "/auth/register", strings.NewReader(`{"email":"otheruser@gmail.com","username":"bypassuser","password":"Password123!"}`))
	bypassRec := httptest.NewRecorder()
	RegisterHandler(bypassRec, bypassReq)
	if bypassRec.Code != http.StatusOK {
		t.Fatalf("expected 200 with bypass, got %d: %s", bypassRec.Code, bypassRec.Body.String())
	}
	var bypassResp models.AuthResponse
	if err := json.Unmarshal(bypassRec.Body.Bytes(), &bypassResp); err != nil {
		t.Fatalf("unmarshal bypassResp: %v", err)
	}
	if bypassResp.RequiresVerification || bypassResp.AccessToken == "" {
		t.Fatalf("expected immediate JWT token when Resend domain is unverified, got %+v", bypassResp)
	}
}
