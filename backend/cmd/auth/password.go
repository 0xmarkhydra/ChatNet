package main

import (
	"context"
	"encoding/json"
	"errors"
	"log"
	"net/http"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/mailer"
	"github.com/jackc/pgx/v5"
	"golang.org/x/crypto/bcrypt"
)

type passwordChangeRequest struct {
	NewPassword     string  `json:"newPassword"`
	CurrentPassword *string `json:"currentPassword"`
	Token           *string `json:"token"`
	Code            *string `json:"code"`
	TwoFactorCode   string  `json:"twoFactorCode"`
}

func validNewPassword(v string) bool { return len(v) >= 8 && len(v) <= maxPasswordLength }
func hasPassword(hash string) bool   { return hash != "" && hash != "!" }
func (p passwordChangeRequest) validProof() bool {
	if !validNewPassword(p.NewPassword) {
		return false
	}
	if p.CurrentPassword != nil {
		return p.Token == nil && p.Code == nil && len(*p.CurrentPassword) > 0 && len(*p.CurrentPassword) <= maxPasswordLength
	}
	return p.Token != nil && p.Code != nil && len(*p.Token) == 43 && tokenRE.MatchString(*p.Token) && codeRE.MatchString(*p.Code)
}
func passwordPendingKey(id int64, token string) string {
	return "chatnet:password-change:" + strconv.FormatInt(id, 10) + ":" + twoFactorHash("password-change", token)
}
func (s *server) passwordCodeHash(token, code string) string {
	return s.otpHash("password-change:"+token, code)
}

func (s *server) getPasswordStatus(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	var hash string
	var changedAt *time.Time
	if err := s.db.QueryRow(r.Context(), "SELECT password_hash,password_changed_at FROM users WHERE id=$1", claims.UserID).Scan(&hash, &changedAt); err != nil {
		httpx.Error(w, 503, "password status unavailable")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, map[string]any{"hasPassword": hasPassword(hash), "changedAt": changedAt})
}
func (s *server) sendPasswordChangeCode(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	w.Header().Set("Cache-Control", "no-store")
	if !s.allow(w, r, "password-code-account", strconv.FormatInt(claims.UserID, 10), 3, 10*time.Minute) ||
		!s.allow(w, r, "password-code-ip", clientIP(r, s.trustedProxies), 10, 10*time.Minute) {
		return
	}
	client, err := mailer.New(s.resendKey, s.emailFrom, s.resendBase)
	if err != nil || s.redis == nil {
		httpx.Error(w, 503, "password verification unavailable")
		return
	}
	var email string
	if err = s.db.QueryRow(r.Context(), "SELECT email FROM users WHERE id=$1", claims.UserID).Scan(&email); err != nil {
		httpx.Error(w, 503, "password verification unavailable")
		return
	}
	token, err := randomURL(32)
	if err != nil {
		httpx.Error(w, 503, "password verification unavailable")
		return
	}
	code, err := newOTP()
	if err != nil {
		httpx.Error(w, 503, "password verification unavailable")
		return
	}
	raw, err := json.Marshal(map[string]string{"codeHash": s.passwordCodeHash(token, code)})
	if err != nil {
		httpx.Error(w, 503, "password verification unavailable")
		return
	}
	key := passwordPendingKey(claims.UserID, token)
	if err = s.redis.Set(r.Context(), key, raw, signupTTL).Err(); err != nil {
		httpx.Error(w, 503, "password verification unavailable")
		return
	}
	err = client.Send(r.Context(), mailer.Message{To: email, Subject: "Mã đổi mật khẩu ChatNet", Text: "Mã đổi mật khẩu ChatNet của bạn là " + code + ". Mã hết hạn sau 10 phút. Nếu bạn không yêu cầu, hãy bỏ qua email này."}, "chatnet-password-code-"+twoFactorHash("password-mail", token))
	if err != nil {
		_ = s.redis.Del(r.Context(), key, key+":attempts").Err()
		httpx.Error(w, 502, "cannot send password verification email")
		return
	}
	httpx.JSON(w, 200, map[string]any{"token": token, "expiresInSeconds": int(signupTTL.Seconds())})
}
func (s *server) consumePasswordCode(ctx context.Context, id int64, token, code string) (bool, error) {
	if s.redis == nil {
		return false, errors.New("password verification unavailable")
	}
	key := passwordPendingKey(id, token)
	codeHash := s.passwordCodeHash(token, code)
	result, err := consumeOTPScript.Run(ctx, s.redis, []string{key, key + ":attempts"}, codeHash, maxOTPAttempts).Text()
	if err != nil {
		return false, err
	}
	var pending struct {
		CodeHash string `json:"codeHash"`
	}
	// The existing Lua script returns the consumed payload only on success.
	if json.Unmarshal([]byte(result), &pending) != nil {
		return false, nil
	}
	return pending.CodeHash == codeHash, nil
}
func (s *server) putPassword(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	w.Header().Set("Cache-Control", "no-store")
	var body passwordChangeRequest
	if !decodeAuthBody(w, r, &body) {
		return
	}
	if !validNewPassword(body.NewPassword) {
		httpx.Error(w, 400, "new password must be 8 to 72 bytes")
		return
	}
	if !body.validProof() {
		httpx.Error(w, 400, "provide exactly one password verification method")
		return
	}
	if !sessionIDPattern.MatchString(claims.SessionID) {
		httpx.Error(w, 401, "session expired")
		return
	}
	if !s.allow(w, r, "password-change-account", strconv.FormatInt(claims.UserID, 10), 10, 10*time.Minute) ||
		!s.allow(w, r, "password-change-ip", clientIP(r, s.trustedProxies), 40, 10*time.Minute) {
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 503, "cannot change password")
		return
	}
	defer tx.Rollback(r.Context())
	u, hash, err := lockTwoFactorUser(r.Context(), tx, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "cannot change password")
		return
	}
	var current string
	err = tx.QueryRow(r.Context(), `SELECT session_id::text FROM auth_sessions WHERE user_id=$1 AND session_id=$2::uuid AND expires_at>NOW() FOR UPDATE`, u.ID, claims.SessionID).Scan(&current)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 401, "session expired")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot verify session")
		return
	}
	if body.CurrentPassword != nil && (!hasPassword(hash) || bcrypt.CompareHashAndPassword([]byte(hash), []byte(*body.CurrentPassword)) != nil) {
		httpx.Error(w, 401, "incorrect password verification")
		return
	}
	f, err := readTwoFactor(r.Context(), tx, u.ID)
	if err != nil {
		httpx.Error(w, 503, "cannot change password")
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
	if body.CurrentPassword == nil {
		ok, err := s.consumePasswordCode(r.Context(), u.ID, *body.Token, *body.Code)
		if err != nil {
			httpx.Error(w, 503, "password verification unavailable")
			return
		}
		if !ok {
			httpx.Error(w, 401, "incorrect or expired password verification")
			return
		}
	}
	newHash, err := bcrypt.GenerateFromPassword([]byte(body.NewPassword), bcrypt.DefaultCost)
	if err != nil {
		httpx.Error(w, 503, "cannot change password")
		return
	}
	var changed time.Time
	err = tx.QueryRow(r.Context(), `UPDATE users SET password_hash=$2,password_changed_at=NOW() WHERE id=$1 RETURNING password_changed_at`, u.ID, string(newHash)).Scan(&changed)
	if err != nil {
		httpx.Error(w, 503, "cannot change password")
		return
	}
	// A first-factor ticket created before the change must not mint a new session.
	if _, err = tx.Exec(r.Context(), "DELETE FROM two_factor_login_tickets WHERE user_id=$1", u.ID); err != nil {
		httpx.Error(w, 503, "cannot revoke login tickets")
		return
	}
	rows, err := tx.Query(r.Context(), `DELETE FROM auth_sessions WHERE user_id=$1 AND session_id<>$2::uuid RETURNING session_id::text`, u.ID, current)
	if err != nil {
		httpx.Error(w, 503, "cannot revoke other sessions")
		return
	}
	var revoked []string
	for rows.Next() {
		var id string
		if err = rows.Scan(&id); err != nil {
			rows.Close()
			httpx.Error(w, 503, "cannot revoke other sessions")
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
		httpx.Error(w, 503, "cannot change password")
		return
	}
	if len(revoked) > 0 {
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		s.notifySessionRevoked(ctx, u.ID, revoked...)
		cancel()
	}
	// A failed notification never rolls back the already committed password change.
	if client, err := mailer.New(s.resendKey, s.emailFrom, s.resendBase); err == nil {
		ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
		if err = client.Send(ctx, mailer.Message{To: u.Email, Subject: "Mật khẩu ChatNet đã được đổi", Text: "Mật khẩu ChatNet của bạn vừa được đổi. Nếu bạn không thực hiện thay đổi này, hãy kiểm tra các phiên đăng nhập."}, ""); err != nil {
			log.Print("password change notification failed")
		}
		cancel()
	} else {
		log.Print("password change notification unavailable")
	}
	httpx.JSON(w, 200, map[string]any{"hasPassword": true, "changedAt": changed})
}
