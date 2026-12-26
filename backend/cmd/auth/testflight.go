package main

import (
	"bytes"
	"encoding/json"
	"log"
	"net/http"
	"net/mail"
	"os"
	"strings"
	"time"

	"chatnet/internal/httpx"
	"github.com/golang-jwt/jwt/v5"
)

const publicBetaGroup = "4618e433-eaf9-4311-ac54-d3677900a448"

func (s *server) inviteTester(w http.ResponseWriter, r *http.Request) {
	var input struct {
		Email string `json:"email"`
	}
	if !decodeAuthBody(w, r, &input) {
		return
	}
	email := strings.ToLower(strings.TrimSpace(input.Email))
	addr, err := mail.ParseAddress(email)
	if !validEmail(email) || err != nil || addr.Address != email {
		httpx.Error(w, 400, "invalid email")
		return
	}
	kid, issuer := os.Getenv("TESTFLIGHT_KEY_ID"), os.Getenv("TESTFLIGHT_ISSUER_ID")
	pem := os.Getenv("TESTFLIGHT_PRIVATE_KEY")
	if kid == "" || issuer == "" || pem == "" || s.limiter.Redis == nil {
		httpx.Error(w, 503, "invites unavailable")
		return
	}
	if !s.allow(w, r, "testflight-ip", clientIP(r, s.trustedProxies), 10, 10*time.Minute) ||
		!s.allow(w, r, "testflight-email", twoFactorHash("testflight", email), 2, time.Hour) ||
		!s.allow(w, r, "testflight-group", publicBetaGroup, 100, time.Hour) {
		return
	}
	key, err := jwt.ParseECPrivateKeyFromPEM([]byte(pem))
	if err != nil {
		httpx.Error(w, 503, "invites unavailable")
		return
	}
	now := time.Now()
	token := jwt.NewWithClaims(jwt.SigningMethodES256, jwt.MapClaims{
		"iss": issuer, "iat": now.Unix(), "exp": now.Add(2 * time.Minute).Unix(), "aud": "appstoreconnect-v1",
	})
	token.Header["kid"] = kid
	signed, err := token.SignedString(key)
	if err != nil {
		httpx.Error(w, 503, "invites unavailable")
		return
	}
	status, err := postBetaTester(r, email, signed, http.DefaultTransport)
	if err != nil || status != http.StatusCreated {
		log.Printf("TestFlight invitation failed: Apple HTTP %d", status)
		httpx.Error(w, 502, "invites unavailable")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func postBetaTester(r *http.Request, email, signed string, transport http.RoundTripper) (int, error) {
	payload, _ := json.Marshal(map[string]any{"data": map[string]any{
		"type": "betaTesters", "attributes": map[string]string{"email": email},
		"relationships": map[string]any{"betaGroups": map[string]any{"data": []map[string]string{{"type": "betaGroups", "id": publicBetaGroup}}}},
	}})
	req, err := http.NewRequestWithContext(r.Context(), http.MethodPost, "https://api.appstoreconnect.apple.com/v1/betaTesters", bytes.NewReader(payload))
	if err != nil {
		return 0, err
	}
	req.Header.Set("Authorization", "Bearer "+signed)
	req.Header.Set("Content-Type", "application/json")
	client := http.Client{Transport: transport, Timeout: 8 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	res, err := client.Do(req)
	if err != nil {
		return 0, err
	}
	defer res.Body.Close()
	return res.StatusCode, nil
}
