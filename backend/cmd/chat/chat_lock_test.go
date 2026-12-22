package main

import (
	"testing"
	"time"
)

func TestChatLockPINHashAndVerify(t *testing.T) {
	pepper := []byte("test-pepper-secret")
	hash, err := hashChatLockPIN(pepper, 42, "123456")
	if err != nil {
		t.Fatalf("hash failed: %v", err)
	}
	if !verifyChatLockPIN(pepper, 42, "123456", hash) {
		t.Fatal("expected valid PIN to verify")
	}
	if verifyChatLockPIN(pepper, 42, "654321", hash) {
		t.Fatal("expected wrong PIN to fail")
	}
	if verifyChatLockPIN(pepper, 99, "123456", hash) {
		t.Fatal("expected PIN bound to another user to fail")
	}
	if verifyChatLockPIN([]byte("other-pepper"), 42, "123456", hash) {
		t.Fatal("expected wrong pepper to fail")
	}
}

func TestChatLockBackoffDuration(t *testing.T) {
	cases := []struct {
		attempts int
		want     time.Duration
	}{
		{0, 0},
		{4, 0},
		{5, time.Minute},
		{6, 2 * time.Minute},
		{7, 4 * time.Minute},
		{20, 24 * time.Hour},
	}
	for _, tc := range cases {
		if got := chatLockBackoffDuration(tc.attempts); got != tc.want {
			t.Errorf("attempts=%d: got %v, want %v", tc.attempts, got, tc.want)
		}
	}
}

func TestValidChatLockPIN(t *testing.T) {
	for _, pin := range []string{"000000", "123456", "987654"} {
		if !validChatLockPIN.MatchString(pin) {
			t.Errorf("expected %q to be valid", pin)
		}
	}
	for _, pin := range []string{"", "1234", "12345", "1234567", "12345a"} {
		if validChatLockPIN.MatchString(pin) {
			t.Errorf("expected %q to be invalid", pin)
		}
	}
}
