package main

import (
	"context"
	"errors"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

type twoFactorState struct {
	encrypted      []byte
	enabled        bool
	lastStep       int64
	recoveryHashes []string
}

func lockTwoFactorUser(ctx context.Context, tx pgx.Tx, id int64) (user, string, error) {
	var u user
	var passwordHash string
	err := tx.QueryRow(ctx, `SELECT id,email,username,display_name,created_at,password_hash FROM users WHERE id=$1 FOR UPDATE`, id).
		Scan(&u.ID, &u.Email, &u.Username, &u.DisplayName, &u.CreatedAt, &passwordHash)
	return u, passwordHash, err
}
func readTwoFactor(ctx context.Context, tx pgx.Tx, id int64) (twoFactorState, error) {
	var f twoFactorState
	err := tx.QueryRow(ctx, `SELECT secret_encrypted,enabled,last_totp_step,recovery_hashes FROM user_two_factor WHERE user_id=$1 FOR UPDATE`, id).
		Scan(&f.encrypted, &f.enabled, &f.lastStep, &f.recoveryHashes)
	if errors.Is(err, pgx.ErrNoRows) {
		return f, nil
	}
	return f, err
}

// The caller holds the user row lock; consuming a code and the protected action
// must commit in the same transaction.
func (s *server) consumeTwoFactorCode(ctx context.Context, tx pgx.Tx, id int64, f twoFactorState, code string) error {
	if index := recoveryCodeIndex(f.recoveryHashes, code); index >= 0 && f.enabled {
		remaining := append(append([]string{}, f.recoveryHashes[:index]...), f.recoveryHashes[index+1:]...)
		_, err := tx.Exec(ctx, "UPDATE user_two_factor SET recovery_hashes=$2 WHERE user_id=$1", id, remaining)
		return err
	}
	if !codeRE.MatchString(code) {
		return errTwoFactorCode
	}
	plain, err := decryptTwoFactorSecret(s.totpKey, f.encrypted, id)
	if err != nil {
		return err
	}
	step, ok := matchingTOTPStep(plain, code, time.Now(), f.lastStep)
	if !ok {
		return errTwoFactorCode
	}
	_, err = tx.Exec(ctx, "UPDATE user_two_factor SET last_totp_step=$2 WHERE user_id=$1", id, step)
	return err
}
func (s *server) twoFactorStatus(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	var enabled bool
	var remaining int
	err := s.db.QueryRow(r.Context(), `SELECT enabled,cardinality(recovery_hashes) FROM user_two_factor WHERE user_id=$1`, claims.UserID).Scan(&enabled, &remaining)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 503, "two-factor status unavailable")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, map[string]any{"enabled": enabled, "recoveryCodesRemaining": remaining})
}
func (s *server) twoFactorSetup(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	w.Header().Set("Cache-Control", "no-store")
	if len(s.totpKey) != 32 {
		httpx.Error(w, 503, "two-factor setup unavailable")
		return
	}
	if !s.allow(w, r, "2fa-setup", strconv.FormatInt(claims.UserID, 10), 6, 10*time.Minute) {
		return
	}
	plain, encoded, err := newTwoFactorSecret()
	if err != nil {
		httpx.Error(w, 503, "two-factor setup unavailable")
		return
	}
	encrypted, err := encryptTwoFactorSecret(s.totpKey, plain, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "two-factor setup unavailable")
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 503, "two-factor setup unavailable")
		return
	}
	defer tx.Rollback(r.Context())
	u, _, err := lockTwoFactorUser(r.Context(), tx, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "two-factor setup unavailable")
		return
	}
	f, err := readTwoFactor(r.Context(), tx, u.ID)
	if err != nil {
		httpx.Error(w, 503, "two-factor setup unavailable")
		return
	}
	if f.enabled {
		httpx.Error(w, 409, "two-factor authentication already enabled")
		return
	}
	_, err = tx.Exec(r.Context(), `INSERT INTO user_two_factor(user_id,secret_encrypted) VALUES($1,$2)
 ON CONFLICT(user_id) DO UPDATE SET secret_encrypted=EXCLUDED.secret_encrypted,last_totp_step=-1,recovery_hashes='{}' WHERE NOT user_two_factor.enabled`, u.ID, encrypted)
	if err != nil || tx.Commit(r.Context()) != nil {
		httpx.Error(w, 503, "two-factor setup unavailable")
		return
	}
	params := url.Values{"secret": {encoded}, "issuer": {"ChatNet"}, "algorithm": {"SHA1"}, "digits": {"6"}, "period": {"30"}}
	uri := "otpauth://totp/" + url.PathEscape("ChatNet:"+u.Email) + "?" + params.Encode()
	httpx.JSON(w, 200, map[string]any{"secret": encoded, "otpauthUrl": uri})
}
func (s *server) twoFactorEnable(w http.ResponseWriter, r *http.Request) {
	s.twoFactorChange(w, r, "enable")
}
func (s *server) twoFactorRecovery(w http.ResponseWriter, r *http.Request) {
	s.twoFactorChange(w, r, "recovery")
}
func (s *server) twoFactorDisable(w http.ResponseWriter, r *http.Request) {
	s.twoFactorChange(w, r, "disable")
}

func (s *server) twoFactorChange(w http.ResponseWriter, r *http.Request, action string) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	w.Header().Set("Cache-Control", "no-store")
	var body struct {
		Code string `json:"code"`
	}
	if !decodeAuthBody(w, r, &body) {
		return
	}
	body.Code = strings.TrimSpace(body.Code)
	if !s.allow(w, r, "2fa-account", strconv.FormatInt(claims.UserID, 10), 10, 10*time.Minute) || !s.allow(w, r, "2fa-manage-ip", clientIP(r, s.trustedProxies), 40, 10*time.Minute) {
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 503, "two-factor operation unavailable")
		return
	}
	defer tx.Rollback(r.Context())
	if _, _, err = lockTwoFactorUser(r.Context(), tx, claims.UserID); err != nil {
		httpx.Error(w, 503, "two-factor operation unavailable")
		return
	}
	f, err := readTwoFactor(r.Context(), tx, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "two-factor operation unavailable")
		return
	}
	if len(f.encrypted) == 0 || f.enabled == (action == "enable") {
		httpx.Error(w, 409, "two-factor state does not allow this operation")
		return
	}
	if err = s.consumeTwoFactorCode(r.Context(), tx, claims.UserID, f, body.Code); err != nil {
		twoFactorCodeError(w, err)
		return
	}
	if action == "disable" {
		if _, err = tx.Exec(r.Context(), "DELETE FROM user_two_factor WHERE user_id=$1", claims.UserID); err == nil {
			_, err = tx.Exec(r.Context(), "DELETE FROM two_factor_login_tickets WHERE user_id=$1", claims.UserID)
		}
		if err == nil {
			err = recordSecurityAction(r.Context(), tx, claims.UserID, "two_factor_disabled", s.requestSecurityInfo(r))
		}
		if err != nil || tx.Commit(r.Context()) != nil {
			httpx.Error(w, 503, "two-factor operation unavailable")
			return
		}
		httpx.JSON(w, 200, map[string]any{"enabled": false, "recoveryCodesRemaining": 0})
		return
	}
	codes, hashes, err := newRecoveryCodes()
	if err != nil {
		httpx.Error(w, 503, "two-factor operation unavailable")
		return
	}
	_, err = tx.Exec(r.Context(), `UPDATE user_two_factor SET enabled=TRUE,recovery_hashes=$2 WHERE user_id=$1`, claims.UserID, hashes)
	if err == nil && action == "enable" {
		err = recordSecurityAction(r.Context(), tx, claims.UserID, "two_factor_enabled", s.requestSecurityInfo(r))
	}
	if err != nil || tx.Commit(r.Context()) != nil {
		httpx.Error(w, 503, "two-factor operation unavailable")
		return
	}
	httpx.JSON(w, 200, map[string]any{"enabled": true, "recoveryCodes": codes, "recoveryCodesRemaining": len(codes)})
}
func twoFactorCodeError(w http.ResponseWriter, err error) {
	if errors.Is(err, errTwoFactorCode) {
		httpx.Error(w, 401, "invalid or used two-factor code")
	} else {
		httpx.Error(w, 503, "two-factor operation unavailable")
	}
}

func (s *server) twoFactorVerify(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	var body struct {
		Ticket string `json:"ticket"`
		Code   string `json:"code"`
	}
	if !decodeAuthBody(w, r, &body) {
		return
	}
	body.Code = strings.TrimSpace(body.Code)
	if len(body.Ticket) != 43 || !tokenRE.MatchString(body.Ticket) {
		httpx.Error(w, 400, "invalid two-factor ticket")
		return
	}
	hash := twoFactorHash("ticket", body.Ticket)
	if !s.allow(w, r, "2fa-ticket", hash, 5, twoFactorTTL) || !s.allow(w, r, "2fa-verify-ip", clientIP(r, s.trustedProxies), 40, 10*time.Minute) {
		return
	}
	var id int64
	err := s.db.QueryRow(r.Context(), "SELECT user_id FROM two_factor_login_tickets WHERE token_hash=$1", hash).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 410, "two-factor ticket expired or used")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "two-factor verification unavailable")
		return
	}
	if !s.allow(w, r, "2fa-account", strconv.FormatInt(id, 10), 10, 10*time.Minute) {
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 503, "two-factor verification unavailable")
		return
	}
	defer tx.Rollback(r.Context())
	u, _, err := lockTwoFactorUser(r.Context(), tx, id)
	if err != nil {
		httpx.Error(w, 503, "two-factor verification unavailable")
		return
	}
	var expires time.Time
	var attempts int
	err = tx.QueryRow(r.Context(), "SELECT expires_at,attempts FROM two_factor_login_tickets WHERE token_hash=$1 AND user_id=$2 FOR UPDATE", hash, id).Scan(&expires, &attempts)
	if errors.Is(err, pgx.ErrNoRows) || (err == nil && !time.Now().Before(expires)) {
		httpx.Error(w, 410, "two-factor ticket expired or used")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "two-factor verification unavailable")
		return
	}
	if attempts >= 5 {
		httpx.Error(w, 429, "too many attempts; request a new ticket")
		return
	}
	f, err := readTwoFactor(r.Context(), tx, id)
	if err != nil {
		httpx.Error(w, 503, "two-factor verification unavailable")
		return
	}
	if !f.enabled {
		httpx.Error(w, 410, "two-factor ticket expired or used")
		return
	}
	err = s.consumeTwoFactorCode(r.Context(), tx, id, f, body.Code)
	if errors.Is(err, errTwoFactorCode) {
		_, e := tx.Exec(r.Context(), "UPDATE two_factor_login_tickets SET attempts=attempts+1 WHERE token_hash=$1", hash)
		if e == nil {
			e = recordSecurityFailure(r.Context(), tx, id, s.requestSecurityInfo(r))
		}
		if e != nil || tx.Commit(r.Context()) != nil {
			httpx.Error(w, 503, "two-factor verification unavailable")
			return
		}
		httpx.Error(w, 401, "invalid or used two-factor code")
		return
	}
	if err != nil {
		twoFactorCodeError(w, err)
		return
	}
	if _, err = tx.Exec(r.Context(), "DELETE FROM two_factor_login_tickets WHERE token_hash=$1", hash); err != nil {
		httpx.Error(w, 503, "two-factor verification unavailable")
		return
	}
	eventID, newDevice, err := recordSecurityLogin(r.Context(), tx, u.ID, "login", s.requestSecurityInfo(r))
	if err != nil {
		httpx.Error(w, 503, "cannot save session")
		return
	}
	result, err := s.issueSession(r.Context(), tx, u, r.UserAgent())
	if err != nil || tx.Commit(r.Context()) != nil {
		httpx.Error(w, 503, "cannot save session")
		return
	}
	httpx.JSON(w, 200, result)
	if newDevice {
		go s.notifyNewSecurityDevice(u, eventID)
	}
}
