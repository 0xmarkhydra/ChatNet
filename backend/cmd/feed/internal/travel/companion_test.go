package travel

import (
	"fmt"
	"math/rand"
	"reflect"
	"strings"
	"testing"
)

func TestCompanionNamesContract(t *testing.T) {
	long := strings.Repeat("a", 65)
	legal := strings.Repeat("a", 64)
	for _, tc := range []struct {
		name string
		raw  string
		want []string
	}{
		{"empty", "", []string{}},
		{"normalization and duplicates", " Alice , BOB, alice,\u0110A ", []string{"alice", "bob", "alice", "\u0111a"}},
		{"invalid and blank", ", ,a\tb," + long + "," + legal + ",Bob", []string{legal, "bob"}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if got := CompanionNames(tc.raw); !reflect.DeepEqual(got, tc.want) {
				t.Fatalf("names=%q want %q", got, tc.want)
			}
		})
	}
	var raw []string
	var want []string
	for i := 0; i < 30; i++ {
		name := fmt.Sprintf("friend%d", i)
		raw = append(raw, "", name)
		if i < 20 {
			want = append(want, name)
		}
	}
	if got := CompanionNames(strings.Join(raw, ",")); !reflect.DeepEqual(got, want) {
		t.Fatalf("cap/order=%q want %q", got, want)
	}
}

func TestCompanionNamesMatchesOriginalSelection(t *testing.T) {
	rng := rand.New(rand.NewSource(7852))
	samples := []string{"", " ", "a", " A, b , A ", ",a,,b,", "\u0110a, NGUY\u1ec4N", "\u0301", strings.Repeat("a", 64), strings.Repeat("a", 65), "a\tb", "\xff", "\uFFFD", "\u00a0name\u00a0"}
	for i := 0; i < 1200; i++ {
		parts := make([]string, rng.Intn(100))
		for j := range parts {
			parts[j] = samples[rng.Intn(len(samples))]
		}
		raw := strings.Join(parts, ",")
		want := []string{}
		for _, name := range strings.Split(raw, ",") {
			name = strings.ToLower(strings.TrimSpace(name))
			if ValidText(name, 64) && len(want) < 20 {
				want = append(want, name)
			}
		}
		if got := CompanionNames(raw); !reflect.DeepEqual(got, want) {
			t.Fatalf("fixture %d: names=%q want %q", i, got, want)
		}
	}
}
