package authx

import (
	"fmt"
	"testing"
	"time"
)

func BenchmarkParseJWTKeyRotation(b *testing.B) {
	for _, n := range []int{0, 1, 8, 32} {
		b.Run(fmt.Sprint(n), func(b *testing.B) {
			const current = "fixture-current-jwt"
			retired := make([]string, n)
			for i := range retired {
				retired[i] = fmt.Sprintf("fixture-retired-%d", i)
			}
			if err := InstallJWTRotation(current, NewSecretRotation(retired, time.Now().Add(time.Hour))); err != nil {
				b.Fatal(err)
			}
			b.Cleanup(func() { jwtRotation.Store(nil) })
			cases := []struct {
				name, key string
				valid     bool
			}{{"active", current, true}, {"forged", "fixture-unrelated", false}}
			if n > 0 {
				cases = append(cases, struct {
					name, key string
					valid     bool
				}{"oldest", retired[n-1], true})
			}
			for _, tc := range cases {
				b.Run(tc.name, func(b *testing.B) {
					raw, err := Sign(tc.key, 1, "fixture", "Fixture", "fixture-session")
					if err != nil {
						b.Fatal(err)
					}
					b.ReportAllocs()
					b.ResetTimer()
					for i := 0; i < b.N; i++ {
						c, err := Parse(current, raw)
						if tc.valid && (err != nil || c.UserID != 1) || !tc.valid && err == nil {
							b.Fatal("unexpected verification result")
						}
					}
				})
			}
		})
	}
}
