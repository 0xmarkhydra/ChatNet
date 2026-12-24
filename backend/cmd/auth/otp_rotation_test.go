package main

import (
	"testing"
	"time"

	"chatnet/internal/authx"
)

func TestOTPHashesAcceptRetiredPepperUntilDeadline(t *testing.T) {
	s := &server{otpPepper: "new-pepper", otpRotation: authx.NewSecretRotation([]string{"old-pepper"}, time.Now().Add(time.Hour))}
	hashes := s.otpHashes("token", "123456")
	if len(hashes) != 2 || hashes[0] != s.otpHash("token", "123456") || hashes[1] != otpHashWith("old-pepper", "token", "123456") {
		t.Fatalf("expected current then retired hash, got %v", hashes)
	}
	args := s.otpScriptArgs("token", "123456")
	if len(args) != 3 || args[0] != hashes[0] || args[1] != maxOTPAttempts || args[2] != hashes[1] {
		t.Fatalf("script arguments must keep ARGV[1] current and ARGV[2] the attempt limit: %v", args)
	}

	s.otpRotation = authx.NewSecretRotation([]string{"old-pepper"}, time.Now().Add(-time.Second))
	if got := s.otpHashes("token", "123456"); len(got) != 1 {
		t.Fatalf("retired pepper must stop after the deadline, got %v", got)
	}
}

func TestOTPPepperRotationFollowsJWTWhenPepperIsUnset(t *testing.T) {
	jwt := authx.NewSecretRotation([]string{"old-jwt"}, time.Now().Add(time.Hour))
	env := func(values map[string]string) func(string, string) string {
		return func(key, fallback string) string {
			if value, ok := values[key]; ok {
				return value
			}
			return fallback
		}
	}
	rotation, err := otpPepperRotation(env(nil), jwt)
	if err != nil || rotation.Retired() != 1 {
		t.Fatalf("without OTP_PEPPER the JWT rotation must apply: %v %+v", err, rotation)
	}
	rotation, err = otpPepperRotation(env(map[string]string{"OTP_PEPPER": "pepper"}), jwt)
	if err != nil || rotation.Retired() != 0 {
		t.Fatalf("an explicit OTP_PEPPER must use its own rotation: %v %+v", err, rotation)
	}
}
