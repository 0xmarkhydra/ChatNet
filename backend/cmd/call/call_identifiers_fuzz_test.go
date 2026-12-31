package main

import (
	"math"
	"strings"
	"testing"
)

// Check the public identifier grammar byte-for-byte, including non-ASCII
// lookalikes, embedded delimiters, wrong prefixes and exact payload length.
func FuzzOpaqueCallIDGrammar(f *testing.F) {
	const valid = "0123456789abcdefABCDEF0123456789"
	for _, id := range []string{
		"", "call_", "call_" + valid, "cn_" + valid,
		"call_" + valid[:31], "call_" + valid + "0",
		"call_" + valid[:31] + "/", "call_" + valid[:31] + "\x00",
		"call_" + valid[:31] + "é", "call_" + valid[:31] + "g",
		"call_" + strings.Repeat("F", 32),
	} {
		f.Add(id)
	}
	f.Fuzz(func(t *testing.T, value string) {
		want := len(value) == 37 && value[:5] == "call_"
		if want {
			for i := 5; i < len(value); i++ {
				b := value[i]
				if !(b >= '0' && b <= '9' || b >= 'a' && b <= 'f' || b >= 'A' && b <= 'F') {
					want = false
					break
				}
			}
		}
		if got := validOpaqueID(value, "call_"); got != want {
			t.Fatalf("opaque ID accepted=%t; want %t for %q", got, want, value)
		}
	})
}

// A positive base-ten int64 is a valid speaker; leading plus and zeros
// are intentionally accepted by the existing parser. The independent
// arithmetic oracle checks overflow before multiplication.
func FuzzRemoteSpeakerIdentity(f *testing.F) {
	for _, identity := range []string{
		"", "u_", "u_0", "u_-1", "u_+42", "u_00042", "u_42",
		"u_9223372036854775807", "u_9223372036854775808",
		"u_+9223372036854775807", "u_0009223372036854775807",
		"u_1e2", "u_0x1", "u_1_2", "u_ 42", "u_42\n",
		"u_４２", "u_42\x00", "U_42",
	} {
		f.Add(identity)
	}
	f.Fuzz(func(t *testing.T, identity string) {
		var expected int64
		valid := len(identity) >= 3 && identity[:2] == "u_"
		if valid {
			start := 2
			if identity[start] == '+' {
				start++
			}
			valid = start < len(identity)
			for i := start; valid && i < len(identity); i++ {
				b := identity[i]
				if b < '0' || b > '9' {
					valid = false
					break
				}
				d := int64(b - '0')
				if expected > (math.MaxInt64-d)/10 {
					valid = false
					break
				}
				expected = expected*10 + d
			}
			valid = valid && expected > 0
		}
		id, ok := parseRemoteSpeakerID(identity)
		if ok != valid || ok && id != expected {
			t.Fatalf("speaker parsed=(%d,%t), want=(%d,%t) for %q", id, ok, expected, valid, identity)
		}
	})
}
