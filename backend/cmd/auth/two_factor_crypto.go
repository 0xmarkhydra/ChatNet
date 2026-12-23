package main

import (
	"crypto/aes"
	"crypto/cipher"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha1"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base32"
	"encoding/base64"
	"encoding/binary"
	"encoding/hex"
	"errors"
	"fmt"
	"strconv"
	"time"
)

const twoFactorTTL = 5 * time.Minute

var errTwoFactorCode = errors.New("invalid or used two-factor code")
var errTwoFactorKey = errors.New("two-factor encryption is unavailable")

func parseTwoFactorKey(value string) []byte {
	key, err := base64.StdEncoding.DecodeString(value)
	if err != nil || len(key) != 32 {
		return nil
	}
	return key
}
func twoFactorAEAD(key []byte) (cipher.AEAD, error) {
	if len(key) != 32 {
		return nil, errTwoFactorKey
	}
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	return cipher.NewGCM(block)
}
func encryptTwoFactorSecret(key, plain []byte, userID int64) ([]byte, error) {
	a, err := twoFactorAEAD(key)
	if err != nil {
		return nil, err
	}
	nonce := make([]byte, a.NonceSize())
	if _, err := rand.Read(nonce); err != nil {
		return nil, err
	}
	return a.Seal(nonce, nonce, plain, []byte(strconv.FormatInt(userID, 10))), nil
}
func decryptTwoFactorSecret(key, encrypted []byte, userID int64) ([]byte, error) {
	a, err := twoFactorAEAD(key)
	if err != nil {
		return nil, err
	}
	if len(encrypted) < a.NonceSize()+a.Overhead() {
		return nil, errTwoFactorKey
	}
	plain, err := a.Open(nil, encrypted[:a.NonceSize()], encrypted[a.NonceSize():], []byte(strconv.FormatInt(userID, 10)))
	if err != nil {
		return nil, errTwoFactorKey
	}
	return plain, nil
}
func newTwoFactorSecret() ([]byte, string, error) {
	plain := make([]byte, 20)
	if _, err := rand.Read(plain); err != nil {
		return nil, "", err
	}
	return plain, base32.StdEncoding.WithPadding(base32.NoPadding).EncodeToString(plain), nil
}
func totpCode(plain []byte, step int64, digits int) string {
	var counter [8]byte
	binary.BigEndian.PutUint64(counter[:], uint64(step))
	mac := hmac.New(sha1.New, plain)
	mac.Write(counter[:])
	sum := mac.Sum(nil)
	offset := sum[len(sum)-1] & 15
	value := binary.BigEndian.Uint32(sum[offset:offset+4]) & 0x7fffffff
	modulus := uint32(1)
	for i := 0; i < digits; i++ {
		modulus *= 10
	}
	return fmt.Sprintf("%0*d", digits, value%modulus)
}
func matchingTOTPStep(plain []byte, code string, now time.Time, last int64) (int64, bool) {
	if !codeRE.MatchString(code) {
		return 0, false
	}
	current := now.Unix() / 30
	for step := current + 1; step >= current-1; step-- {
		if step >= 0 && step > last && subtle.ConstantTimeCompare([]byte(totpCode(plain, step, 6)), []byte(code)) == 1 {
			return step, true
		}
	}
	return 0, false
}
func twoFactorHash(kind, value string) string {
	digest := sha256.Sum256([]byte("chatnet-2fa-" + kind + "-v1\x00" + value))
	return hex.EncodeToString(digest[:])
}
func newRecoveryCodes() ([]string, []string, error) {
	codes, hashes := make([]string, 10), make([]string, 10)
	for i := range codes {
		value, err := randomURL(16)
		if err != nil {
			return nil, nil, err
		}
		codes[i] = value
		hashes[i] = twoFactorHash("recovery", value)
	}
	return codes, hashes, nil
}
func recoveryCodeIndex(hashes []string, code string) int {
	if len(code) != 22 {
		return -1
	}
	hash := twoFactorHash("recovery", code)
	for i, h := range hashes {
		if subtle.ConstantTimeCompare([]byte(hash), []byte(h)) == 1 {
			return i
		}
	}
	return -1
}
