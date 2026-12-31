package authx

import (
	"errors"
	"fmt"
	"strings"
	"sync/atomic"
	"time"

	"github.com/golang-jwt/jwt/v5"
)

// SecretRotation keeps retired secrets usable for verification only, until a
// fixed handover deadline. New credentials are always signed with the current
// secret, so once the deadline passes every retired secret stops working.
type SecretRotation struct {
	previous []string
	until    time.Time
}

// NewSecretRotation returns a rotation that accepts previous secrets strictly
// before until. Empty entries are ignored.
func NewSecretRotation(previous []string, until time.Time) SecretRotation {
	kept := make([]string, 0, len(previous))
	for _, secret := range previous {
		if secret = strings.TrimSpace(secret); secret != "" {
			kept = append(kept, secret)
		}
	}
	if len(kept) == 0 {
		return SecretRotation{}
	}
	return SecretRotation{previous: kept, until: until}
}

// LoadSecretRotation reads "<name>_PREVIOUS" (comma-separated) and
// "<name>_PREVIOUS_UNTIL" (RFC 3339). A previous secret without a valid
// deadline is a configuration error: retired secrets must never live forever.
func LoadSecretRotation(env func(key, fallback string) string, name string) (SecretRotation, error) {
	raw := env(name+"_PREVIOUS", "")
	if strings.TrimSpace(raw) == "" {
		return SecretRotation{}, nil
	}
	untilRaw := env(name+"_PREVIOUS_UNTIL", "")
	until, err := time.Parse(time.RFC3339, strings.TrimSpace(untilRaw))
	if err != nil {
		return SecretRotation{}, fmt.Errorf("%s_PREVIOUS_UNTIL must be an RFC 3339 time when %s_PREVIOUS is set", name, name)
	}
	return NewSecretRotation(strings.Split(raw, ","), until), nil
}

// Accepted lists the retired secrets still accepted at now.
func (r SecretRotation) Accepted(now time.Time) []string {
	if len(r.previous) == 0 || !now.Before(r.until) {
		return nil
	}
	return append([]string(nil), r.previous...)
}

// Until reports the handover deadline; it is zero when nothing is retired.
func (r SecretRotation) Until() time.Time { return r.until }

// Retired reports how many previous secrets are configured.
func (r SecretRotation) Retired() int { return len(r.previous) }

type installedRotation struct {
	current          string
	rotation         SecretRotation
	now              func() time.Time
	currentKey       []byte
	verificationKeys jwt.VerificationKeySet
}

var jwtRotation atomic.Pointer[installedRotation]

// InstallJWTRotation registers retired JWT secrets for the process. It is
// called once at service start, before serving. Verification with any other
// current secret (for example in tests) ignores the rotation.
func InstallJWTRotation(current string, rotation SecretRotation) error {
	if strings.TrimSpace(current) == "" {
		return errors.New("current JWT secret is required")
	}
	for _, secret := range rotation.previous {
		if secret == current {
			return errors.New("JWT_SECRET_PREVIOUS must not contain the current JWT_SECRET")
		}
	}
	// Keep immutable verification bytes in the installed snapshot; Parse checks the deadline for every request.
	installed := &installedRotation{current: current, rotation: rotation, now: time.Now, currentKey: []byte(current)}
	if len(rotation.previous) > 0 {
		keys := make([]jwt.VerificationKey, 1, 1+len(rotation.previous))
		keys[0] = installed.currentKey
		for _, secret := range rotation.previous {
			keys = append(keys, []byte(secret))
		}
		installed.verificationKeys = jwt.VerificationKeySet{Keys: keys}
	}
	jwtRotation.Store(installed)
	return nil
}

// VerificationSecrets returns the current secret first, followed by retired
// secrets still inside their handover window for that current secret.
func VerificationSecrets(current string) []string {
	secrets := []string{current}
	installed := jwtRotation.Load()
	if installed == nil || installed.current != current {
		return secrets
	}
	return append(secrets, installed.rotation.Accepted(installed.now())...)
}

// InstallJWTRotationFromEnv loads JWT_SECRET_PREVIOUS and
// JWT_SECRET_PREVIOUS_UNTIL, installs them for current and logs the window.
func InstallJWTRotationFromEnv(env func(key, fallback string) string, current string, logf func(string, ...any)) (SecretRotation, error) {
	rotation, err := LoadSecretRotation(env, "JWT_SECRET")
	if err != nil {
		return SecretRotation{}, err
	}
	if err := InstallJWTRotation(current, rotation); err != nil {
		return SecretRotation{}, err
	}
	if logf != nil && rotation.Retired() > 0 {
		logf("jwt rotation: %d retired secret(s) accepted until %s", rotation.Retired(), rotation.Until().UTC().Format(time.RFC3339))
	}
	return rotation, nil
}
