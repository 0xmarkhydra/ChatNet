package travel

import (
	"math/rand"
	"reflect"
	"slices"
	"strings"
	"testing"
)

func TestNormalizePollDraftContract(t *testing.T) {
	long := strings.Repeat("\u1ec5", 81)
	legal := strings.Repeat("\u1ec5", 80)
	for _, tc := range []struct {
		name   string
		places []string
		days   int
		want   []string
		err    error
	}{
		{"trim and retain case", []string{"  Hu\u1ebf ", " \u0110\u00e0 N\u1eb5ng "}, 1, []string{"Hu\u1ebf", "\u0110\u00e0 N\u1eb5ng"}, nil},
		{"four places and fourteen days", []string{"A", "B", "C", legal}, 14, []string{"A", "B", "C", legal}, nil},
		{"one place", []string{"A"}, 3, nil, ErrPollSettings},
		{"empty list", nil, 3, nil, ErrPollSettings},
		{"five places", []string{"A", "B", "C", "D", "E"}, 3, nil, ErrPollSettings},
		{"duplicate", []string{"A", " a "}, 3, nil, ErrPollPlaces},
		{"unicode duplicate", []string{"\u0110A", "\u0111a"}, 3, nil, ErrPollPlaces},
		{"blank", []string{"A", " "}, 3, nil, ErrPollPlaces},
		{"over limit", []string{"A", long}, 3, nil, ErrPollPlaces},
		{"days zero", []string{"A", "B"}, 0, nil, ErrPollSettings},
		{"days fifteen", []string{"A", "B"}, 15, nil, ErrPollSettings},
		{"invalid places precedence", []string{"A", ""}, 0, nil, ErrPollPlaces},
		{"invalid beyond valid count", []string{"A", "B", "C", "D", "a"}, 3, nil, ErrPollPlaces},
	} {
		t.Run(tc.name, func(t *testing.T) {
			source := slices.Clone(tc.places)
			got, err := NormalizePollDraft(source, tc.days)
			if err != tc.err || !reflect.DeepEqual(got, tc.want) {
				t.Fatalf("places=%q err=%v, want %q %v", got, err, tc.want, tc.err)
			}
			if !reflect.DeepEqual(source, tc.places) {
				t.Fatalf("source mutated: %q", source)
			}
			if len(got) > 0 {
				got[0] = "changed"
				if !reflect.DeepEqual(source, tc.places) {
					t.Fatal("result aliases source")
				}
			}
		})
	}
}

func TestNormalizePollDraftMatchesPreviousRules(t *testing.T) {
	rng := rand.New(rand.NewSource(1872))
	samples := []string{"", "A", " a ", "B", "\u0110A", "\u0111a", " Hu\u1ebf ", "\uFFFD", "\xff", "a\tb", strings.Repeat("x", 80), strings.Repeat("x", 81)}
	for i := 0; i < 1500; i++ {
		places := make([]string, rng.Intn(8))
		for j := range places {
			places[j] = samples[rng.Intn(len(samples))]
		}
		days := rng.Intn(18) - 1
		want := slices.Clone(places)
		seen := map[string]bool{}
		var wantErr error
		for j, place := range want {
			place = strings.TrimSpace(place)
			key := strings.ToLower(place)
			if !ValidText(place, 80) || seen[key] {
				wantErr = ErrPollPlaces
				break
			}
			seen[key] = true
			want[j] = place
		}
		if wantErr == nil && (len(want) < 2 || len(want) > 4 || days < 1 || days > 14) {
			wantErr = ErrPollSettings
		}
		if wantErr != nil {
			want = nil
		}
		got, err := NormalizePollDraft(places, days)
		if err != wantErr || !reflect.DeepEqual(got, want) {
			t.Fatalf("fixture %d: places=%q err=%v want %q %v", i, got, err, want, wantErr)
		}
	}
}
