package authx

import (
	"encoding/base64"
	"fmt"
	"strings"
	"sync"
	"testing"
	"time"
)

func TestJWTMultiKeyRotationContract(t *testing.T) {
	const current = "fixture-current-multikey"
	retired := []string{"fixture-old-0", "fixture-old-1", "fixture-old-2", "fixture-old-3"}
	now := time.Now()
	deadline := now.Add(time.Hour)
	for _, past := range []bool{false, true} {
		t.Run(fmt.Sprint(past), func(t *testing.T) {
			at := now
			if past {
				at = deadline
			}
			installRotationForTest(t, current, NewSecretRotation(retired, deadline), at)
			for i, key := range append([]string{current, "fixture-unrelated"}, retired...) {
				for _, expired := range []bool{false, true} {
					for _, uid := range []int64{0, 42} {
						expiry := now.Add(time.Hour)
						if expired {
							expiry = now.Add(-time.Hour)
						}
						raw, err := signWithExpiry(key, uid, expiry)
						if err != nil {
							t.Fatal(err)
						}
						got, err := Parse(current, raw)
						want := uid > 0 && !expired && (i == 0 || i >= 2 && !past)
						if (err == nil) != want || want && got.UserID != uid {
							t.Fatalf("case key-index=%d expired=%v uid=%d accepted=%v", i, expired, uid, err == nil)
						}
					}
				}
			}
		})
	}
}

func FuzzJWTMultiKeyRotationContract(f *testing.F) {
	f.Add(uint8(4), uint8(4), false, false, false, false)
	f.Add(uint8(32), uint8(32), true, false, false, false)
	f.Add(uint8(0), uint8(1), false, false, false, true)
	f.Fuzz(func(t *testing.T, nRaw, idxRaw uint8, after, expired, invalidUID, tamper bool) {
		n := int(nRaw % 33)
		idx := int(idxRaw) % (n + 2)
		const current = "fixture-rotation-current"
		keys := make([]string, n)
		for i := range keys {
			keys[i] = fmt.Sprintf("fixture-retired-key-%d", i)
		}
		now := time.Now()
		deadline := now.Add(time.Hour)
		at := now
		if after {
			at = deadline
		}
		installRotationForTest(t, current, NewSecretRotation(keys, deadline), at)
		key := current
		if idx == n+1 {
			key = "fixture-unrelated-key"
		} else if idx > 0 {
			key = keys[idx-1]
		}
		uid := int64(1)
		if invalidUID {
			uid = 0
		}
		expiry := now.Add(time.Hour)
		if expired {
			expiry = now.Add(-time.Hour)
		}
		raw, err := signWithExpiry(key, uid, expiry)
		if err != nil {
			t.Fatal(err)
		}
		if tamper {
			parts := strings.Split(raw, ".")
			sig, err := base64.RawURLEncoding.DecodeString(parts[2])
			if err != nil || len(sig) == 0 {
				t.Fatal("invalid fixture signature")
			}
			sig[0] ^= 1
			parts[2] = base64.RawURLEncoding.EncodeToString(sig)
			raw = strings.Join(parts, ".")
		}
		got, err := Parse(current, raw)
		want := !tamper && !expired && !invalidUID && (idx == 0 || idx <= n && !after)
		if (err == nil) != want || want && got.UserID != uid {
			t.Fatal("rotation acceptance contract mismatch")
		}
	})
}

func TestJWTConcurrentRotationSnapshots(t *testing.T) {
	const current = "fixture-current-concurrent"
	const previous = "fixture-retired-concurrent"
	active, err := Sign(current, 42, "fixture", "Fixture")
	if err != nil {
		t.Fatal(err)
	}
	retired, err := Sign(previous, 42, "fixture", "Fixture")
	if err != nil {
		t.Fatal(err)
	}
	forged, err := Sign("fixture-wrong-concurrent", 42, "fixture", "Fixture")
	if err != nil {
		t.Fatal(err)
	}
	values := []string{previous, "fixture-retired-other"}
	accepted := NewSecretRotation(values, time.Now().Add(time.Hour))
	values[0] = "fixture-mutated-input"
	expired := NewSecretRotation([]string{previous}, time.Now().Add(-time.Hour))
	if err := InstallJWTRotation(current, accepted); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { jwtRotation.Store(nil) })
	if _, err := Parse(current, retired); err != nil {
		t.Fatal("retired key changed when caller slice mutated")
	}
	var wg sync.WaitGroup
	wg.Add(1)
	go func() {
		defer wg.Done()
		for i := 0; i < 250; i++ {
			r := accepted
			if i%2 == 0 {
				r = expired
			}
			if err := InstallJWTRotation(current, r); err != nil {
				t.Error(err)
				return
			}
		}
	}()
	for range 4 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for i := 0; i < 250; i++ {
				if c, err := Parse(current, active); err != nil || c.UserID != 42 {
					t.Error("current token rejected during rotation")
					return
				}
				if c, err := Parse(current, retired); err == nil && c.UserID != 42 {
					t.Error("retired token identity changed")
					return
				}
				if _, err := Parse(current, forged); err == nil {
					t.Error("unrelated token accepted during rotation")
					return
				}
			}
		}()
	}
	wg.Wait()
	if err := InstallJWTRotation(current, expired); err != nil {
		t.Fatal(err)
	}
	if _, err := Parse(current, retired); err == nil {
		t.Fatal("expired handover still accepts retired token")
	}
}
