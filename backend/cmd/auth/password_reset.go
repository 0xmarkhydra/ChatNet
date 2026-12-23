package main

import (
	"context"
	"crypto/subtle"
	"encoding/json"
	"errors"
	"log"
	"net/http"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/httpx"
	"chatnet/internal/mailer"
	"github.com/jackc/pgx/v5"
	"github.com/redis/go-redis/v9"
	"golang.org/x/crypto/bcrypt"
)

type passwordResetPending struct {
	UserID   int64  `json:"userId"`
	EmailKey string `json:"emailKey"`
	Version  string `json:"version"`
	CodeHash string `json:"codeHash"`
}

func resetPendingKey(token string) string {
	return "chatnet:password-reset:" + twoFactorHash("password-reset", token)
}

func (s *server) resetCodeHash(token, code string) string {
	return s.otpHash("password-reset:"+token, code)
}

func (s *server) forgotPassword(w http.ResponseWriter, r *http.Request) {
	started := time.Now()
	w.Header().Set("Cache-Control", "no-store")
	var body struct {
		Email string `json:"email"`
	}
	if !decodeAuthBody(w, r, &body) {
		return
	}
	email := strings.ToLower(strings.TrimSpace(body.Email))
	if !validEmail(email) {
		httpx.Error(w, 400, "invalid email")
		return
	}
	if s.redis == nil {
		httpx.Error(w, 503, "password reset unavailable")
		return
	}
	emailKey := twoFactorHash("password-reset-email", email)
	if !s.allow(w, r, "password-forgot-email", emailKey, 3, 10*time.Minute) ||
		!s.allow(w, r, "password-forgot-ip", clientIP(r, s.trustedProxies), 10, 10*time.Minute) {
		return
	}
	client, err := mailer.New(s.resendKey, s.emailFrom, s.resendBase)
	if err != nil {
		httpx.Error(w, 503, "password reset unavailable")
		return
	}
	token, err := randomURL(32)
	if err != nil {
		httpx.Error(w, 503, "password reset unavailable")
		return
	}
	code, err := newOTP()
	if err != nil {
		httpx.Error(w, 503, "password reset unavailable")
		return
	}
	var id int64
	var hash string
	err = s.db.QueryRow(r.Context(), "SELECT id,password_hash FROM users WHERE email=$1", email).Scan(&id, &hash)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 503, "password reset unavailable")
		return
	}
	pending := passwordResetPending{UserID: id, EmailKey: emailKey, Version: twoFactorHash("password-reset-version", hash), CodeHash: s.resetCodeHash(token, code)}
	raw, err := json.Marshal(pending)
	if err != nil || s.redis.Set(r.Context(), resetPendingKey(token), raw, signupTTL).Err() != nil {
		httpx.Error(w, 503, "password reset unavailable")
		return
	}
	// Same DB/Redis work for both paths. Provider latency/failure must never reveal account existence.
	if id != 0 {
		go func() {
			ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
			defer cancel()
			if err := client.Send(ctx, mailer.Message{To: email, Subject: "Mã đặt lại mật khẩu ChatNet", Text: "Mã đặt lại mật khẩu ChatNet của bạn là " + code + ". Mã hết hạn sau 10 phút. Nếu bạn không yêu cầu, hãy bỏ qua email này."}, "chatnet-password-reset-"+twoFactorHash("password-reset-mail", token)); err != nil {
				log.Print("password reset mail unavailable")
			}
		}()
	}
	if remaining := 100*time.Millisecond - time.Since(started); remaining > 0 {
		timer := time.NewTimer(remaining)
		defer timer.Stop()
		select {
		case <-timer.C:
		case <-r.Context().Done():
			return
		}
	}
	httpx.JSON(w, 200, map[string]any{"token": token, "expiresInSeconds": int(signupTTL.Seconds())})
}

func (s *server) resetPassword(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	var body struct {
		Token         string `json:"token"`
		Code          string `json:"code"`
		NewPassword   string `json:"newPassword"`
		TwoFactorCode string `json:"twoFactorCode"`
	}
	if !decodeAuthBody(w, r, &body) {
		return
	}
	if !validNewPassword(body.NewPassword) || len(body.Token) != 43 || !tokenRE.MatchString(body.Token) || !codeRE.MatchString(body.Code) {
		httpx.Error(w, 400, "invalid password reset request")
		return
	}
	if s.redis == nil {
		httpx.Error(w, 503, "password reset unavailable")
		return
	}
	if !s.allow(w, r, "password-reset-ip", clientIP(r, s.trustedProxies), 40, 10*time.Minute) {
		return
	}
	key := resetPendingKey(body.Token)
	raw, err := s.redis.Get(r.Context(), key).Bytes()
	if errors.Is(err, redis.Nil) {
		httpx.Error(w, 401, "incorrect or expired password verification")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "password reset unavailable")
		return
	}
	var pending passwordResetPending
	if err = json.Unmarshal(raw, &pending); err != nil || pending.EmailKey == "" {
		httpx.Error(w, 503, "password reset unavailable")
		return
	}
	if !s.allow(w, r, "password-reset-email", pending.EmailKey, 12, 10*time.Minute) {
		return
	}
	codeHash := s.resetCodeHash(body.Token, body.Code)
	consume := func() (bool, error) {
		result, err := consumeOTPScript.Run(r.Context(), s.redis, []string{key, key + ":attempts"}, codeHash, maxOTPAttempts).Text()
		if err != nil {
			return false, err
		}
		var proof passwordResetPending
		return json.Unmarshal([]byte(result), &proof) == nil && proof.UserID == pending.UserID && proof.CodeHash == codeHash, nil
	}
	// Wrong OTP attempts use the existing atomic counter. A correct OTP remains usable
	// after an incorrect second factor, and is consumed only before the protected change.
	if subtle.ConstantTimeCompare([]byte(pending.CodeHash), []byte(codeHash)) != 1 || pending.UserID == 0 {
		if _, err = consume(); err != nil {
			httpx.Error(w, 503, "password reset unavailable")
			return
		}
		httpx.Error(w, 401, "incorrect or expired password verification")
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 503, "cannot reset password")
		return
	}
	defer tx.Rollback(r.Context())
	u, hash, err := lockTwoFactorUser(r.Context(), tx, pending.UserID)
	if errors.Is(err, pgx.ErrNoRows) || (err == nil && twoFactorHash("password-reset-version", hash) != pending.Version) {
		httpx.Error(w, 401, "incorrect or expired password verification")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot reset password")
		return
	}
	f, err := readTwoFactor(r.Context(), tx, u.ID)
	if err != nil {
		httpx.Error(w, 503, "cannot reset password")
		return
	}
	if f.enabled {
		if !s.allow(w, r, "2fa-account", strconv.FormatInt(u.ID, 10), 10, 10*time.Minute) {
			return
		}
		if err = s.consumeTwoFactorCode(r.Context(), tx, u.ID, f, strings.TrimSpace(body.TwoFactorCode)); err != nil {
			twoFactorCodeError(w, err)
			return
		}
	}
	ok, err := consume()
	if err != nil {
		httpx.Error(w, 503, "password reset unavailable")
		return
	}
	if !ok {
		httpx.Error(w, 401, "incorrect or expired password verification")
		return
	}
	newHash, err := bcrypt.GenerateFromPassword([]byte(body.NewPassword), bcrypt.DefaultCost)
	if err != nil {
		httpx.Error(w, 503, "cannot reset password")
		return
	}
	if _, err = tx.Exec(r.Context(), `UPDATE users SET password_hash=$2,password_changed_at=NOW() WHERE id=$1`, u.ID, string(newHash)); err != nil {
		httpx.Error(w, 503, "cannot reset password")
		return
	}
	if _, err = tx.Exec(r.Context(), "DELETE FROM two_factor_login_tickets WHERE user_id=$1", u.ID); err != nil {
		httpx.Error(w, 503, "cannot revoke login tickets")
		return
	}
	rows, err := tx.Query(r.Context(), `DELETE FROM auth_sessions WHERE user_id=$1 RETURNING session_id::text`, u.ID)
	if err != nil {
		httpx.Error(w, 503, "cannot revoke sessions")
		return
	}
	var revoked []string
	for rows.Next() {
		var id string
		if err = rows.Scan(&id); err != nil {
			rows.Close()
			httpx.Error(w, 503, "cannot revoke sessions")
			return
		}
		revoked = append(revoked, id)
	}
	err = rows.Err()
	rows.Close()
	if err == nil {
		err = recordSecurityAction(r.Context(), tx, u.ID, "password_changed", s.requestSecurityInfo(r))
	}
	if err != nil || tx.Commit(r.Context()) != nil {
		httpx.Error(w, 503, "cannot reset password")
		return
	}
	if len(revoked) > 0 {
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		s.notifySessionRevoked(ctx, u.ID, revoked...)
		cancel()
	}
	if client, err := mailer.New(s.resendKey, s.emailFrom, s.resendBase); err == nil {
		ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
		if err = client.Send(ctx, mailer.Message{To: u.Email, Subject: "Mật khẩu ChatNet đã được đặt lại", Text: "Mật khẩu ChatNet của bạn vừa được đặt lại. Nếu bạn không yêu cầu, hãy liên hệ hỗ trợ."}, ""); err != nil {
			log.Print("password reset notification failed")
		}
		cancel()
	} else {
		log.Print("password reset notification unavailable")
	}
	httpx.JSON(w, 200, map[string]bool{"ok": true})
}
