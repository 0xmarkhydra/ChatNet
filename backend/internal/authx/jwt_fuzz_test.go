package authx

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"github.com/golang-jwt/jwt/v5"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"testing"
	"time"
	"unicode/utf8"
)

const fuzzJWTSecret = "synthetic-jwt-fixture-only"

func FuzzJWTAuthenticatedRoundTrip(f *testing.F) {
	f.Add(int64(1), "user", "Tên người dùng", "test-session", uint8(0), uint8(1))
	f.Add(int64(9223372036854775807), "🧳", "旅行", "", uint8(31), uint8(255))
	f.Add(int64(0), "", "", "", uint8(17), uint8(0))
	f.Fuzz(func(t *testing.T, uid int64, user, name, sid string, index, flip uint8) {
		if len(user)+len(name)+len(sid) > 4096 || !utf8.ValidString(user) || !utf8.ValidString(name) || !utf8.ValidString(sid) {
			return
		}
		raw, err := Sign(fuzzJWTSecret, uid, user, name, sid)
		if err != nil {
			t.Fatal(err)
		}
		claims, err := Parse(fuzzJWTSecret, raw)
		if uid <= 0 {
			if err == nil {
				t.Fatal("nonpositive uid accepted")
			}
			return
		}
		if err != nil || claims.UserID != uid || claims.Username != user || claims.DisplayName != name || claims.SessionID != sid || claims.Subject != strconv.FormatInt(uid, 10) || claims.ExpiresAt == nil || !claims.ExpiresAt.Time.After(time.Now()) {
			t.Fatal("authenticated round trip mismatch")
		}
		fields := strings.Split(raw, ".")
		sig, err := base64.RawURLEncoding.DecodeString(fields[2])
		if err != nil || len(sig) != sha256.Size {
			t.Fatal("signature encoding")
		}
		sig[int(index)%len(sig)] ^= flip | 1
		fields[2] = base64.RawURLEncoding.EncodeToString(sig)
		if _, err := Parse(fuzzJWTSecret, strings.Join(fields, ".")); err == nil {
			t.Fatal("tampered signature accepted")
		}
		if _, err := Parse(fuzzJWTSecret+"-wrong", raw); err == nil {
			t.Fatal("wrong signing key accepted")
		}
	})
}

func FuzzJWTParseSignatureInvariant(f *testing.F) {
	raw, err := Sign(fuzzJWTSecret, 1, "fixture", "fixture")
	if err != nil {
		f.Fatal(err)
	}
	for _, seed := range []string{"", raw, "a.b.c", "eyJhbGciOiJub25lIn0.e30.", "...", "\x00\xff"} {
		f.Add(seed)
	}
	f.Fuzz(func(t *testing.T, raw string) {
		if len(raw) > 16384 {
			return
		}
		c, err := Parse(fuzzJWTSecret, raw)
		if err != nil {
			return
		}
		parts := strings.Split(raw, ".")
		if len(parts) != 3 || c == nil || c.UserID <= 0 || c.ExpiresAt == nil {
			t.Fatal("invalid accepted token shape")
		}
		sig, err := base64.RawURLEncoding.DecodeString(parts[2])
		if err != nil {
			t.Fatal("invalid signature encoding accepted")
		}
		mac := hmac.New(sha256.New, []byte(fuzzJWTSecret))
		_, _ = mac.Write([]byte(parts[0] + "." + parts[1]))
		if !hmac.Equal(sig, mac.Sum(nil)) {
			t.Fatal("accepted token lacks independent HMAC verification")
		}
	})
}

func FuzzQueryTokenEndpointIsolation(f *testing.F) {
	f.Add("GET", "/api/events", " token ", "")
	f.Add("POST", "/api/events", "query", "")
	f.Add("GET", "/api/events/", "query", "Bearer header")
	f.Add("GET", "/api/users/search", "query", "bEaReR  abc ")
	f.Fuzz(func(t *testing.T, method, path, query, header string) {
		if len(method)+len(path)+len(query)+len(header) > 4096 {
			return
		}
		req := &http.Request{Method: method, URL: &url.URL{Path: path, RawQuery: url.Values{"token": []string{query}}.Encode()}, Header: http.Header{"Authorization": []string{header}}}
		want := ""
		trimmed := strings.TrimSpace(header)
		if len(trimmed) >= 7 && strings.EqualFold(trimmed[:7], "bearer ") {
			want = strings.TrimSpace(trimmed[7:])
		} else if method == http.MethodGet && path == "/api/events" {
			want = strings.TrimSpace(query)
		}
		if got := TokenFromRequest(req); got != want {
			t.Fatal("credential source isolation mismatch")
		}
	})
}
func TestJWTRejectsAlternateAlgorithms(t *testing.T) {
	c := Claims{UserID: 1, RegisteredClaims: jwt.RegisteredClaims{Subject: "1", ExpiresAt: jwt.NewNumericDate(time.Now().Add(time.Hour))}}
	for _, tc := range []struct {
		method jwt.SigningMethod
		key    any
	}{
		{jwt.SigningMethodHS384, []byte(fuzzJWTSecret)},
		{jwt.SigningMethodHS512, []byte(fuzzJWTSecret)},
		{jwt.SigningMethodNone, jwt.UnsafeAllowNoneSignatureType},
	} {
		t.Run(tc.method.Alg(), func(t *testing.T) {
			raw, err := jwt.NewWithClaims(tc.method, c).SignedString(tc.key)
			if err != nil {
				t.Fatal(err)
			}
			if _, err = Parse(fuzzJWTSecret, raw); err == nil {
				t.Fatal("accepted disallowed JWT signing algorithm")
			}
		})
	}
}
