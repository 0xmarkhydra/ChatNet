package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/mailer"
	"github.com/redis/go-redis/v9"
)

func (s *server) savePending(ctx context.Context, token string, pending pendingSignup, ttl time.Duration) error {
	raw, err := json.Marshal(pending)
	if err != nil {
		return err
	}
	return s.redis.Set(ctx, signupPendingKey(token), raw, ttl).Err()
}

// Comparison, attempt accounting and consumption are atomic, including concurrent resend/verify.
var consumeOTPScript = redis.NewScript(`
local raw = redis.call('GET', KEYS[1])
if not raw then return '-1' end
local pending = cjson.decode(raw)
local matched = pending.codeHash == ARGV[1]
for i = 3, #ARGV do
	if pending.codeHash == ARGV[i] then matched = true end
end
if not matched then
	local attempts = redis.call('INCR', KEYS[2])
	redis.call('PEXPIRE', KEYS[2], redis.call('PTTL', KEYS[1]))
	local remaining = tonumber(ARGV[2]) - attempts
	if remaining <= 0 then
		redis.call('DEL', KEYS[1], KEYS[2])
		return '0'
	end
	return tostring(remaining)
end
redis.call('DEL', KEYS[1], KEYS[2])
return raw
`)

// otpScriptArgs keeps ARGV[1] the current hash and ARGV[2] the attempt limit;
// retired-pepper hashes follow as ARGV[3..].
func (s *server) otpScriptArgs(token, code string) []any {
	hashes := s.otpHashes(token, code)
	args := []any{hashes[0], maxOTPAttempts}
	for _, hash := range hashes[1:] {
		args = append(args, hash)
	}
	return args
}

func (s *server) consumeOTP(ctx context.Context, token, code string) (pendingSignup, int, error) {
	result, err := consumeOTPScript.Run(ctx, s.redis,
		[]string{signupPendingKey(token), signupAttemptsKey(token)},
		s.otpScriptArgs(token, code)...).Text()
	if err != nil {
		return pendingSignup{}, -1, err
	}
	if result == "-1" {
		return pendingSignup{}, -1, nil
	}
	if len(result) == 1 && result[0] >= '0' && result[0] <= '4' {
		return pendingSignup{}, int(result[0] - '0'), nil
	}
	var pending pendingSignup
	err = json.Unmarshal([]byte(result), &pending)
	return pending, -2, err
}

var replacePendingScript = redis.NewScript(`
local raw = redis.call('GET', KEYS[1])
if not raw or cjson.decode(raw).codeHash ~= ARGV[1] then return 0 end
redis.call('SET', KEYS[1], ARGV[2], 'PX', ARGV[3])
if redis.call('EXISTS', KEYS[2]) == 1 then
	redis.call('PEXPIRE', KEYS[2], ARGV[3])
end
return 1
`)

func (s *server) replacePending(ctx context.Context, token, oldHash string, pending pendingSignup) (bool, error) {
	raw, err := json.Marshal(pending)
	if err != nil {
		return false, err
	}
	result, err := replacePendingScript.Run(ctx, s.redis,
		[]string{signupPendingKey(token), signupAttemptsKey(token)},
		oldHash, raw, signupTTL.Milliseconds()).Int()
	return result == 1, err
}

func (s *server) loadPending(ctx context.Context, token string) (pendingSignup, time.Duration, bool, error) {
	if !tokenRE.MatchString(token) {
		return pendingSignup{}, 0, false, nil
	}
	raw, err := s.redis.Get(ctx, signupPendingKey(token)).Bytes()
	if errors.Is(err, redis.Nil) {
		return pendingSignup{}, 0, false, nil
	}
	if err != nil {
		return pendingSignup{}, 0, false, err
	}

	var pending pendingSignup
	if err := json.Unmarshal(raw, &pending); err != nil {
		_ = s.clearPending(ctx, token)
		return pendingSignup{}, 0, false, nil
	}
	ttl, err := s.redis.TTL(ctx, signupPendingKey(token)).Result()
	if err != nil || ttl <= 0 {
		_ = s.clearPending(ctx, token)
		return pendingSignup{}, 0, false, err
	}
	return pending, ttl, true, nil
}

func (s *server) clearPending(ctx context.Context, token string) error {
	return s.redis.Del(ctx, signupPendingKey(token), signupAttemptsKey(token)).Err()
}

func (s *server) sendOTP(ctx context.Context, email, token, code string) error {
	client, err := mailer.New(s.resendKey, s.emailFrom, s.resendBase)
	if err != nil {
		return err
	}

	subject := "Mã xác minh ChatNet của bạn"
	text := "Mã xác minh ChatNet của bạn là " + code + ". Mã hết hạn sau 10 phút. Nếu bạn không yêu cầu mã này, hãy bỏ qua email."
	html := `<div style="font-family:-apple-system,BlinkMacSystemFont,Segoe UI,sans-serif;max-width:520px;margin:auto;padding:32px;color:#172238">` +
		`<div style="font-size:13px;font-weight:800;color:#4b7600">CHATNET</div>` +
		`<h2 style="margin:12px 0">Xác minh email của bạn</h2>` +
		`<p style="color:#667085">Nhập mã 6 chữ số bên dưới để vào tài khoản ChatNet.</p>` +
		`<div style="font-size:36px;font-weight:800;letter-spacing:9px;margin:28px 0;color:#4b7600">` + code + `</div>` +
		`<p style="color:#8a94a6;font-size:14px">Mã hết hạn sau 10 phút. Nếu bạn không yêu cầu mã này, bạn có thể bỏ qua email.</p></div>`

	idempotency := "chatnet-signup-otp-" + token + "-" + s.otpHash(token, code)[:16]
	return client.Send(ctx, mailer.Message{
		To: email, Subject: subject, HTML: html, Text: text,
	}, idempotency)
}

func (s *server) otpHash(token, code string) string {
	return otpHashWith(s.otpPepper, token, code)
}

// otpHashes lists the hash under the current pepper first, then under each
// retired pepper still inside its handover window.
func (s *server) otpHashes(token, code string) []string {
	hashes := []string{s.otpHash(token, code)}
	for _, pepper := range s.otpRotation.Accepted(time.Now()) {
		hashes = append(hashes, otpHashWith(pepper, token, code))
	}
	return hashes
}

func otpHashWith(pepper, token, code string) string {
	sum := sha256.Sum256([]byte(pepper + "\x00chatnet-signup-email-otp-v1\x00" + token + "\x00" + code))
	return hex.EncodeToString(sum[:])
}

// otpPepperRotation reads OTP_PEPPER_PREVIOUS. Without an explicit OTP_PEPPER
// the pepper is the JWT secret, so it follows the JWT rotation instead.
func otpPepperRotation(env func(key, fallback string) string, jwtRotation authx.SecretRotation) (authx.SecretRotation, error) {
	if env("OTP_PEPPER", "") == "" {
		return jwtRotation, nil
	}
	return authx.LoadSecretRotation(env, "OTP_PEPPER")
}

func signupPendingKey(token string) string {
	return "chatnet:signup-verification:" + token
}

func signupAttemptsKey(token string) string {
	return "chatnet:signup-verification-attempts:" + token
}
