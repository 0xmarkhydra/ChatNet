package languagecatalog

import (
	"strings"
	"testing"
)

func TestEveryLanguageAndPromptName(t *testing.T) {
	explicit := map[string]string{"vi": "Vietnamese", "en": "English", "ja": "Japanese", "ko": "Korean", "zh": "Chinese", "th": "Thai", "fr": "French", "de": "German", "es": "Spanish", "pt": "Portuguese", "ru": "Russian", "ar": "Arabic", "hi": "Hindi", "id": "Indonesian", "ms": "Malay"}
	for code := range supported {
		t.Run(code, func(t *testing.T) {
			for _, raw := range []string{code, strings.ToUpper(code), " \t" + strings.ToUpper(code) + "\n"} {
				if !Valid(raw) || Normalize(raw) != code {
					t.Fatal("supported language normalization changed")
				}
				want := explicit[code]
				if want == "" {
					want = "the language identified by ISO 639-1 code " + code
				}
				if actual := PromptName(raw); actual != want {
					t.Fatalf("name=%q want=%q", actual, want)
				}
			}
		})
	}
	for _, raw := range []string{"unknown", "eng", "zh-Hant", "vi-VN", "\x00", "  ", "😀", "en\nvi"} {
		if Valid(raw) {
			t.Fatalf("unsupported code accepted: %q", raw)
		}
	}
}
func FuzzLanguageNormalization(f *testing.F) {
	for _, s := range []string{"VI", " fr ", "zh-Hant", "\x00", "😀", "\u00a0ko\u00a0"} {
		f.Add(s)
	}
	f.Fuzz(func(t *testing.T, raw string) {
		if len(raw) > 4096 {
			return
		}
		normalized := Normalize(raw)
		if Normalize(normalized) != normalized || Valid(raw) != Valid(normalized) || PromptName(raw) != PromptName(normalized) {
			t.Fatal("normalization is not idempotent")
		}
		if Valid(raw) && (len(normalized) != 2 || normalized[0] < 'a' || normalized[0] > 'z' || normalized[1] < 'a' || normalized[1] > 'z') {
			t.Fatal("invalid supported code shape")
		}
	})
}
