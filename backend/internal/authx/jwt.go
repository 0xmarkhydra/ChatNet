package authx

import (
	"context"
	"errors"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/golang-jwt/jwt/v5"
)

type Claims struct {
	UserID      int64  `json:"uid"`
	Username    string `json:"username"`
	DisplayName string `json:"displayName"`
	SessionID   string `json:"sid,omitempty"`
	jwt.RegisteredClaims
}

type contextKey string

const claimsKey contextKey = "claims"

func Sign(secret string, userID int64, username, displayName string, sessionIDs ...string) (string, error) {
	now := time.Now()
	sid := ""
	if len(sessionIDs) > 0 {
		sid = sessionIDs[0]
	}
	claims := Claims{
		UserID:      userID,
		Username:    username,
		DisplayName: displayName,
		SessionID:   sid,
		RegisteredClaims: jwt.RegisteredClaims{
			Subject:   strconv.FormatInt(userID, 10),
			IssuedAt:  jwt.NewNumericDate(now),
			ExpiresAt: jwt.NewNumericDate(now.Add(24 * time.Hour)),
		},
	}
	return jwt.NewWithClaims(jwt.SigningMethodHS256, claims).SignedString([]byte(secret))
}

// Parse verifies raw with secret and, during a rotation installed for that
// secret, with each retired secret still inside its handover window.
func Parse(secret, raw string) (*Claims, error) {
	// Snapshot the installed key set once, retaining the existing strict deadline.
	// VerificationKeySet lets the JWT library decode and validate claims only once.
	var key any
	if installed := jwtRotation.Load(); installed != nil && installed.current == secret {
		key = installed.currentKey
		if len(installed.rotation.previous) > 0 && installed.now().Before(installed.rotation.until) {
			key = installed.verificationKeys
		}
	}
	token, err := jwt.ParseWithClaims(raw, &Claims{}, func(token *jwt.Token) (any, error) {
		if token.Method != jwt.SigningMethodHS256 {
			return nil, errors.New("unexpected signing method")
		}
		if key != nil {
			return key, nil
		}
		return []byte(secret), nil
	}, jwt.WithExpirationRequired())
	if err != nil {
		return nil, errors.New("invalid token")
	}
	claims, ok := token.Claims.(*Claims)
	if !token.Valid || !ok || claims.UserID <= 0 {
		return nil, errors.New("invalid token")
	}
	return claims, nil
}

func TokenFromRequest(r *http.Request) string {
	header := strings.TrimSpace(r.Header.Get("Authorization"))
	if strings.HasPrefix(strings.ToLower(header), "bearer ") {
		return strings.TrimSpace(header[7:])
	}
	// Only native EventSource (which cannot set Authorization headers) accepts
	// a query bearer. Never accept URL tokens for ordinary REST endpoints.
	if r.Method == http.MethodGet && r.URL.Path == "/api/events" {
		return strings.TrimSpace(r.URL.Query().Get("token"))
	}
	return ""
}

func Middleware(secret string, next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		claims, err := Parse(secret, TokenFromRequest(r))
		if err != nil {
			http.Error(w, "unauthorized", http.StatusUnauthorized)
			return
		}
		next.ServeHTTP(w, r.WithContext(context.WithValue(r.Context(), claimsKey, claims)))
	})
}

func ClaimsFromContext(ctx context.Context) (*Claims, bool) {
	claims, ok := ctx.Value(claimsKey).(*Claims)
	return claims, ok
}
