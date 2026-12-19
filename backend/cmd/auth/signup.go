package main

import (
	"crypto/rand"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"fmt"
	"log"
	"math/big"
	"net/http"
	"strings"
	"time"

	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5/pgconn"
	"golang.org/x/crypto/bcrypt"
)

const (
	signupTTL      = 10 * time.Minute
	maxOTPAttempts = 5
)

type pendingSignup struct {
	EmailOnly      bool   `json:"emailOnly,omitempty"`
	Email          string `json:"email"`
	Username       string `json:"username"`
	DisplayName    string `json:"displayName"`
	PasswordHash   string `json:"passwordHash"`
	CodeHash       string `json:"codeHash"`
	VerificationAt int64  `json:"verificationAt"`
}

func (s *server) registerStart(w http.ResponseWriter, r *http.Request) {
	var body struct {
		Email       string `json:"email"`
		Username    string `json:"username"`
		Password    string `json:"password"`
		DisplayName string `json:"displayName"`
	}
	if !decodeAuthBody(w, r, &body) {
		return
	}

	email := strings.ToLower(strings.TrimSpace(body.Email))
	username := strings.ToLower(strings.TrimSpace(body.Username))
	displayName := strings.TrimSpace(body.DisplayName)

	if !validEmail(email) {
		httpx.Error(w, http.StatusBadRequest, "enter a valid email address")
		return
	}
	emailOnly := r.URL.Path == "/api/auth/email/start" ||
		(body.Username == "" && body.DisplayName == "" && body.Password == "")
	if emailOnly {
		generated, err := newUsername()
		if err != nil {
			httpx.Error(w, http.StatusInternalServerError, "unable to create username")
			return
		}
		username, displayName = generated, generated
	}
	if len(username) < 3 || len(username) > 64 || !validUsername(username) {
		httpx.Error(w, http.StatusBadRequest, "username must be 3-64 characters using letters, numbers, dot, underscore or hyphen")
		return
	}
	if displayName == "" || len(displayName) > 100 {
		httpx.Error(w, http.StatusBadRequest, "displayName is required and must be <= 100 characters")
		return
	}
	if !emailOnly && (len(body.Password) < 8 || len(body.Password) > maxPasswordLength) {
		httpx.Error(w, http.StatusBadRequest, "password must be 8-72 bytes in UTF-8")
		return
	}

	// Fail before consuming rate limits or creating a pending verification token
	// when the email provider cannot possibly send the OTP.
	if strings.TrimSpace(s.resendKey) == "" || strings.TrimSpace(s.emailFrom) == "" {
		log.Printf("signup email unavailable: RESEND_API_KEY or CHATNET_EMAIL_FROM is not configured")
		httpx.Error(w, http.StatusServiceUnavailable, "Dịch vụ gửi mã OTP chưa được cấu hình. Vui lòng liên hệ quản trị viên.")
		return
	}

	if !s.allow(w, r, "signup-email", email, 4, time.Hour) {
		return
	}
	if !s.allow(w, r, "signup-ip", clientIP(r), 20, time.Hour) {
		return
	}

	// Email-only requests reveal account existence only after mailbox verification.
	if !emailOnly {
		var exists bool
		if err := s.db.QueryRow(r.Context(), `
		SELECT EXISTS(SELECT 1 FROM users WHERE email=$1 OR username=$2)`,
			email, username,
		).Scan(&exists); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "unable to check account")
			return
		}
		if exists {
			httpx.Error(w, http.StatusConflict, "email or username already registered")
			return
		}
	}

	// ponytail: OTP-only accounts cannot use password login; add password enrollment when needed.
	passwordHash := "!"
	if !emailOnly {
		hash, err := bcrypt.GenerateFromPassword([]byte(body.Password), bcrypt.DefaultCost)
		if err != nil {
			httpx.Error(w, http.StatusInternalServerError, "unable to secure password")
			return
		}
		passwordHash = string(hash)
	}

	token, err := randomURL(32)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "unable to create verification request")
		return
	}
	code, err := newOTP()
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "unable to create verification code")
		return
	}

	pending := pendingSignup{
		EmailOnly: emailOnly,
		Email:     email, Username: username, DisplayName: displayName,
		PasswordHash:   passwordHash,
		CodeHash:       s.otpHash(token, code),
		VerificationAt: time.Now().UnixMilli(),
	}
	if err := s.savePending(r.Context(), token, pending, signupTTL); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "unable to start email verification")
		return
	}

	if err := s.sendOTP(r.Context(), pending.Email, token, code); err != nil {
		_ = s.clearPending(r.Context(), token)
		log.Printf("signup email failed: %v", err)
		httpx.Error(w, http.StatusBadGateway, "we could not send the verification email")
		return
	}

	httpx.JSON(w, http.StatusAccepted, map[string]any{
		"verificationToken": token,
		"emailMasked":       maskEmail(email),
		"expiresInSeconds":  int(signupTTL.Seconds()),
	})
}

func (s *server) registerVerify(w http.ResponseWriter, r *http.Request) {
	var body struct {
		Token string `json:"token"`
		Code  string `json:"code"`
	}
	if !decodeAuthBody(w, r, &body) {
		return
	}

	token := strings.TrimSpace(body.Token)
	code := strings.TrimSpace(body.Code)
	if !tokenRE.MatchString(token) || !codeRE.MatchString(code) {
		httpx.Error(w, http.StatusBadRequest, "invalid verification token or code")
		return
	}

	if !s.allow(w, r, "signup-verify-token", token, 12, 10*time.Minute) {
		return
	}
	if !s.allow(w, r, "signup-verify-ip", clientIP(r), 60, 10*time.Minute) {
		return
	}

	pending, attemptsLeft, err := s.consumeOTP(r.Context(), token, code)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "verification unavailable")
		return
	}
	if attemptsLeft == -1 {
		httpx.Error(w, http.StatusGone, "verification request expired")
		return
	}

	if attemptsLeft >= 0 {
		if attemptsLeft == 0 {
			httpx.Error(w, http.StatusGone, "too many incorrect codes; request a new code")
			return
		}
		httpx.Error(w, http.StatusUnauthorized, fmt.Sprintf("verification code is incorrect (%d attempts left)", attemptsLeft))
		return
	}

	var u user
	query := `
		INSERT INTO users(email,username,password_hash,display_name,email_verified_at)
		VALUES($1,$2,$3,$4,NOW())`
	if pending.EmailOnly {
		query += ` ON CONFLICT (email) DO UPDATE SET email_verified_at=NOW()`
	}
	query += ` RETURNING id,email,username,display_name,created_at`
	err = s.db.QueryRow(r.Context(), query,
		pending.Email, pending.Username, pending.PasswordHash, pending.DisplayName,
	).Scan(&u.ID, &u.Email, &u.Username, &u.DisplayName, &u.CreatedAt)
	if err != nil {
		var pgErr *pgconn.PgError
		if errors.As(err, &pgErr) && pgErr.Code == "23505" {
			httpx.Error(w, http.StatusConflict, "email or username already registered; request a new code")
		} else {
			httpx.Error(w, http.StatusInternalServerError, "unable to complete verification; request a new code")
		}
		return
	}

	status := http.StatusCreated
	if pending.EmailOnly {
		status = http.StatusOK
	}
	s.startSession(w, r, u, status)
}

func (s *server) registerResend(w http.ResponseWriter, r *http.Request) {
	var body struct {
		Token string `json:"token"`
	}
	if !decodeAuthBody(w, r, &body) {
		return
	}
	token := strings.TrimSpace(body.Token)
	if !tokenRE.MatchString(token) {
		httpx.Error(w, http.StatusBadRequest, "invalid verification token")
		return
	}
	if strings.TrimSpace(s.resendKey) == "" || strings.TrimSpace(s.emailFrom) == "" {
		log.Printf("resend signup email unavailable: RESEND_API_KEY or CHATNET_EMAIL_FROM is not configured")
		httpx.Error(w, http.StatusServiceUnavailable, "Dịch vụ gửi mã OTP chưa được cấu hình. Vui lòng liên hệ quản trị viên.")
		return
	}
	if !s.allow(w, r, "signup-resend-token", token, 3, 10*time.Minute) {
		return
	}
	if !s.allow(w, r, "signup-resend-ip", clientIP(r), 10, 10*time.Minute) {
		return
	}

	pending, _, ok, err := s.loadPending(r.Context(), token)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "verification unavailable")
		return
	}
	if !ok {
		httpx.Error(w, http.StatusGone, "verification request expired")
		return
	}

	code, err := newOTP()
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "unable to create verification code")
		return
	}
	oldHash := pending.CodeHash
	pending.CodeHash = s.otpHash(token, code)
	pending.VerificationAt = time.Now().UnixMilli()
	ok, err = s.replacePending(r.Context(), token, oldHash, pending)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "verification unavailable")
		return
	}
	if !ok {
		httpx.Error(w, http.StatusGone, "verification request expired or changed")
		return
	}

	if err := s.sendOTP(r.Context(), pending.Email, token, code); err != nil {
		log.Printf("resend signup email failed: %v", err)
		httpx.Error(w, http.StatusBadGateway, "we could not resend the verification email")
		return
	}

	httpx.JSON(w, http.StatusOK, map[string]any{
		"verificationToken": token,
		"emailMasked":       maskEmail(pending.Email),
		"expiresInSeconds":  int(signupTTL.Seconds()),
	})
}

func newOTP() (string, error) {
	value, err := rand.Int(rand.Reader, big.NewInt(1_000_000))
	if err != nil {
		return "", err
	}
	return fmt.Sprintf("%06d", value.Int64()), nil
}

func newUsername() (string, error) {
	var buf [8]byte
	if _, err := rand.Read(buf[:]); err != nil {
		return "", err
	}
	return "user_" + hex.EncodeToString(buf[:]), nil
}

func randomURL(size int) (string, error) {
	buf := make([]byte, size)
	if _, err := rand.Read(buf); err != nil {
		return "", err
	}
	return base64.RawURLEncoding.EncodeToString(buf), nil
}
