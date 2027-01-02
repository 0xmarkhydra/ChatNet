package marketplace

import (
	"math/rand"
	"reflect"
	"regexp"
	"strings"
	"testing"
	"unicode/utf8"
)

func TestPriceUnitMatchesPreviousRule(t *testing.T) {
	old := regexp.MustCompile("^[A-Z]{2,16}$")
	rng := rand.New(rand.NewSource(92017))
	alphabet := []rune("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz019_-\u0110\u1ec5\U0001F600 ")
	for i := 0; i < 10000; i++ {
		runes := make([]rune, rng.Intn(24))
		for j := range runes {
			runes[j] = alphabet[rng.Intn(len(alphabet))]
		}
		value := string(runes)
		if got, want := validPriceUnit(value), old.MatchString(value); got != want {
			t.Fatalf("fixture %d: got %v want %v", i, got, want)
		}
	}
	for _, value := range []string{"US", "VND", strings.Repeat("A", 16), "A", strings.Repeat("A", 17), "", "usd", "VN1", "US\n"} {
		if got, want := validPriceUnit(value), old.MatchString(value); got != want {
			t.Fatalf("boundary %q: got %v want %v", value, got, want)
		}
	}
}

func TestNormalizeProductDraftMatchesPreviousRules(t *testing.T) {
	oldUnit := regexp.MustCompile("^[A-Z]{2,16}$")
	old := func(d ProductDraft) bool {
		for _, v := range []*string{d.Title, d.Category, d.Condition, d.City, d.District} {
			if v != nil {
				*v = strings.TrimSpace(*v)
			}
		}
		if d.PriceUnit != nil {
			*d.PriceUnit = strings.ToUpper(strings.TrimSpace(*d.PriceUnit))
		}
		return (d.Title == nil || (utf8.ValidString(*d.Title) && utf8.RuneCountInString(*d.Title) >= 2 && utf8.RuneCountInString(*d.Title) <= 160)) &&
			(d.Description == nil || (utf8.ValidString(*d.Description) && utf8.RuneCountInString(*d.Description) <= 4000)) &&
			(d.PriceAmount == nil || *d.PriceAmount > 0) &&
			(d.PriceUnit == nil || oldUnit.MatchString(*d.PriceUnit)) &&
			(d.Stock == nil || (*d.Stock >= 0 && *d.Stock <= 1000000)) &&
			(d.Category == nil || ValidCategory(*d.Category)) &&
			(d.Condition == nil || ValidCondition(*d.Condition)) &&
			(d.City == nil || ValidArea(*d.City)) &&
			(d.District == nil || ValidArea(*d.District))
	}
	generate := func(seed int64) ProductDraft {
		rng := rand.New(rand.NewSource(seed))
		pick := func(values ...string) *string {
			i := rng.Intn(len(values) + 1)
			if i == len(values) {
				return nil
			}
			return new(values[i])
		}
		amount := []int64{-1, 0, 1, 900}[rng.Intn(4)]
		stock := []int{-1, 0, 1, 1000000, 1000001}[rng.Intn(5)]
		d := ProductDraft{
			Title:       pick("  V\u00e9 t\u00e0u  ", "x", strings.Repeat("\u1ec5", 160), strings.Repeat("x", 161)),
			Description: pick("", "  Japanese text\n  ", strings.Repeat("a", 4001)),
			PriceUnit:   pick(" vnd ", "US", strings.Repeat("A", 16), "A", "VN1"),
			Category:    pick(" electronics ", "other", "cars"), Condition: pick(" new ", "used", "excellent"),
			City: pick(" \u0110\u00e0 N\u1eb5ng ", "", strings.Repeat("a", 81)), District: pick(" District 1 ", "", "123"),
		}
		if rng.Intn(2) == 0 {
			d.PriceAmount = &amount
		}
		if rng.Intn(2) == 0 {
			d.Stock = &stock
		}
		return d
	}
	for i := int64(0); i < 2000; i++ {
		a, b := generate(i), generate(i)
		got, want := NormalizeProductDraft(a), old(b)
		if got != want || !reflect.DeepEqual(a, b) {
			t.Fatalf("fixture %d: result=%v want %v; normalization mismatch", i, got, want)
		}
	}
}
