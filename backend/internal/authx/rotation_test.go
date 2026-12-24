package authx

import (
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/golang-jwt/jwt/v5"
)

func signWithExpiry(secret string, userID int64, expiry time.Time) (string, error) {
	claims := Claims{UserID: userID, RegisteredClaims: jwt.RegisteredClaims{
		Subject:   strconv.FormatInt(userID, 10),
		ExpiresAt: jwt.NewNumericDate(expiry),
	}}
	return jwt.NewWithClaims(jwt.SigningMethodHS256, claims).SignedString([]byte(secret))
}

func installRotationForTest(t *testing.T, current string, rotation SecretRotation, now time.Time) {
	t.Helper()
	if err := InstallJWTRotation(current, rotation); err != nil {
		t.Fatal(err)
	}
	installed := jwtRotation.Load()
	installed.now = func() time.Time { return now }
	t.Cleanup(func() { jwtRotation.Store(nil) })
}

func TestLoadSecretRotationRequiresDeadline(t *testing.T) {
	env := func(values map[string]string) func(string, string) string {
		return func(key, fallback string) string {
			if value, ok := values[key]; ok {
				return value
			}
			return fallback
		}
	}
	if rotation, err := LoadSecretRotation(env(nil), "JWT_SECRET"); err != nil || rotation.Retired() != 0 {
		t.Fatalf("no previous secret should load an empty rotation: %v %+v", err, rotation)
	}
	if _, err := LoadSecretRotation(env(map[string]string{"JWT_SECRET_PREVIOUS": "old"}), "JWT_SECRET"); err == nil {
		t.Fatal("a previous secret without a deadline must be refused")
	}
	if _, err := LoadSecretRotation(env(map[string]string{"JWT_SECRET_PREVIOUS": "old", "JWT_SECRET_PREVIOUS_UNTIL": "next week"}), "JWT_SECRET"); err == nil {
		t.Fatal("an unparsable deadline must be refused")
	}
	rotation, err := LoadSecretRotation(env(map[string]string{
		"JWT_SECRET_PREVIOUS":       " old-a , ,old-b ",
		"JWT_SECRET_PREVIOUS_UNTIL": "2027-01-31T00:00:00Z",
	}), "JWT_SECRET")
	if err != nil || rotation.Retired() != 2 {
		t.Fatalf("unexpected rotation: %v %+v", err, rotation)
	}
}

func TestSecretRotationStopsAtDeadline(t *testing.T) {
	until := time.Date(2027, 1, 31, 0, 0, 0, 0, time.UTC)
	rotation := NewSecretRotation([]string{"old"}, until)
	if got := rotation.Accepted(until.Add(-time.Second)); len(got) != 1 || got[0] != "old" {
		t.Fatalf("retired secret must be accepted before the deadline, got %v", got)
	}
	if got := rotation.Accepted(until); len(got) != 0 {
		t.Fatalf("retired secret must be refused at the deadline, got %v", got)
	}
}

func TestInstallJWTRotationRejectsCurrentSecretAsPrevious(t *testing.T) {
	t.Cleanup(func() { jwtRotation.Store(nil) })
	if err := InstallJWTRotation("same", NewSecretRotation([]string{"same"}, time.Now().Add(time.Hour))); err == nil {
		t.Fatal("current secret listed as previous must be refused")
	}
	if err := InstallJWTRotation(" ", SecretRotation{}); err == nil {
		t.Fatal("empty current secret must be refused")
	}
}

func TestParseAcceptsRetiredSecretOnlyDuringHandover(t *testing.T) {
	old, err := Sign("old-secret", 7, "mong", "Mong", "8f14e45f-ceea-4f1b-9a6f-6a1f8c5e2d11")
	if err != nil {
		t.Fatal(err)
	}
	until := time.Now().Add(time.Hour)
	installRotationForTest(t, "new-secret", NewSecretRotation([]string{"old-secret"}, until), until.Add(-time.Minute))
	claims, err := Parse("new-secret", old)
	if err != nil || claims.UserID != 7 {
		t.Fatalf("token signed with the retired secret must verify during handover: %v", err)
	}
	if _, err := Parse("unrelated-secret", old); err == nil {
		t.Fatal("rotation must only apply to the secret it was installed for")
	}

	installRotationForTest(t, "new-secret", NewSecretRotation([]string{"old-secret"}, until), until)
	if _, err := Parse("new-secret", old); err == nil {
		t.Fatal("token signed with the retired secret must fail after the deadline")
	}
}

func TestParseNeverAcceptsExpiredTokenThroughRetiredSecret(t *testing.T) {
	expired, err := signWithExpiry("old-secret", 7, time.Now().Add(-time.Minute))
	if err != nil {
		t.Fatal(err)
	}
	installRotationForTest(t, "new-secret", NewSecretRotation([]string{"old-secret"}, time.Now().Add(time.Hour)), time.Now())
	if _, err := Parse("new-secret", expired); err == nil {
		t.Fatal("an expired token must stay invalid under any secret")
	}
}

func TestVerificationSecretsListsCurrentFirst(t *testing.T) {
	installRotationForTest(t, "new", NewSecretRotation([]string{"old"}, time.Now().Add(time.Hour)), time.Now())
	if got := strings.Join(VerificationSecrets("new"), ","); got != "new,old" {
		t.Fatalf("unexpected order %q", got)
	}
	if got := strings.Join(VerificationSecrets("other"), ","); got != "other" {
		t.Fatalf("rotation leaked to another secret: %q", got)
	}
}
