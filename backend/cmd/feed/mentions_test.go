package main

import (
	"reflect"
	"regexp"
	"strings"
	"testing"
)

// Independent legacy regex oracle; production uses exact ASCII validation.
var mentionUsernamePattern = regexp.MustCompile(`^[a-zA-Z0-9_.-]{1,64}$`)

func TestMentionUsernameASCIIParity(t *testing.T) {
	for v := 0; v < 256; v++ {
		for _, name := range []string{string(byte(v)), "a" + string(byte(v)) + "b"} {
			if validMentionUsername(name) != mentionUsernamePattern.MatchString(name) {
				t.Fatalf("byte %d parity mismatch", v)
			}
		}
	}
	for n := 0; n <= 65; n++ {
		name := strings.Repeat("a", n)
		if validMentionUsername(name) != mentionUsernamePattern.MatchString(name) {
			t.Fatalf("length %d parity mismatch", n)
		}
	}
}

func TestTaggedUsernames(t *testing.T) {
	cases := []struct {
		name, content string
		want          []string
	}{
		{"plain", "Hello @alice", nil},
		{"tagged", "👥 Cùng với @alice, @bob\nHello", []string{"alice", "bob"}},
		{"checkin", "📍 Hà Nội\n👥 Cùng với @alice\n😊 Đang cảm thấy vui vẻ", []string{"alice"}},
		{"duplicate", "👥 Cùng với @alice, @ALICE, @bob", []string{"alice", "bob"}},
		{"notfirst", "Hello\n👥 Cùng với @alice", nil},
		{"malformed", "👥 Cùng với @alice, no-name", nil},
		{"empty", "👥 Cùng với ", nil},
		{"too-many", "👥 Cùng với @a, @b, @c, @d, @e, @f, @g, @h, @i, @j, @k", nil},
		{"delimiter flood", "👥 Cùng với " + strings.Repeat(",", 4900), nil},
	}
	for _, test := range cases {
		t.Run(test.name, func(t *testing.T) {
			if got := taggedUsernames(test.content); !reflect.DeepEqual(got, test.want) {
				t.Fatalf("got %v, want %v", got, test.want)
			}
		})
	}
}

// taggedUsernamesLegacy is the pre-refactor parser used for parity.
func taggedUsernamesLegacy(content string) []string {
	lines := strings.Split(strings.ReplaceAll(content, "\r\n", "\n"), "\n")
	offset := 0
	if len(lines) > 0 && strings.HasPrefix(lines[0], "📍 ") {
		offset = 1
	}
	if offset >= len(lines) || !strings.HasPrefix(lines[offset], "👥 Cùng với ") {
		return nil
	}
	raw := strings.TrimPrefix(lines[offset], "👥 Cùng với ")
	items := strings.Split(raw, ",")
	if len(items) == 0 || len(items) > 10 {
		return nil
	}
	seen := make(map[string]bool, len(items))
	result := make([]string, 0, len(items))
	for _, item := range items {
		item = strings.TrimSpace(item)
		if !strings.HasPrefix(item, "@") || !mentionUsernamePattern.MatchString(item[1:]) {
			return nil
		}
		username := strings.ToLower(item[1:])
		if !seen[username] {
			seen[username] = true
			result = append(result, username)
		}
	}
	return result
}

func TestTaggedUsernamesPrefixParity(t *testing.T) {
	const tags = "\U0001F465 Cùng với "
	const checkIn = "\U0001F4CD Hà Nội"
	tails := []string{"", "ordinary @bob", tags + "@carol", strings.Repeat("body @eve\n", 350)}
	separators := []string{"\n", "\r\n", "\r\r\n", "\r"}
	firstLines := []string{"", "unrelated @bob", checkIn, checkIn + "\r"}
	tagLines := []string{
		"", tags + "@Alice, @ALICE, @bob ", tags + "@a, @b, @c, @d, @e, @f, @g, @h, @i, @j",
		tags + "@a, @b, @c, @d, @e, @f, @g, @h, @i, @j, @k",
		tags + "@a, invalid", tags + "@alice\r", tags + "@alice\rbob",
	}
	check := func(content string) {
		t.Helper()
		want := taggedUsernamesLegacy(content)
		if got := taggedUsernames(content); !reflect.DeepEqual(got, want) {
			t.Fatalf("content %q: got %v, legacy %v", content, got, want)
		}
	}
	for _, first := range firstLines {
		check(first)
		for _, tags := range tagLines {
			check(tags)
			for _, sep := range separators {
				for _, tail := range tails {
					check(tags + sep + tail)
					check(first + sep + tags + sep + tail)
				}
			}
		}
	}
}

func FuzzTaggedUsernamesPrefixParity(f *testing.F) {
	for _, raw := range []string{"", "Hello @alice", "👥 Cùng với @alice, @ALICE, @bob", "📍 Hà Nội\r\n👥 Cùng với @alice\r\nhello", "👥 Cùng với @alice\r", "👥 Cùng với @alice\xff", "👥 Cùng với " + strings.Repeat(",", 4900), "👥 Cùng với @a, @b, @c, @d, @e, @f, @g, @h, @i, @j, @k"} {
		f.Add(raw)
	}
	f.Fuzz(func(t *testing.T, raw string) {
		want := taggedUsernamesLegacy(raw)
		if got := taggedUsernames(raw); !reflect.DeepEqual(got, want) {
			t.Fatalf("content %q: got %v, legacy %v", raw, got, want)
		}
	})
}

func BenchmarkTaggedUsernamesPrefix(b *testing.B) {
	const tags = "\U0001F465 Cùng với @alice, @bob"
	for _, tc := range []struct{ name, content string }{
		{"shortPlain", "Hello @alice"},
		{"shortTagged", tags + "\nHello"},
		{"longLF", tags + "\n" + strings.Repeat("ordinary @person\n", 235)},
		{"longCRLF", tags + "\r\n" + strings.Repeat("ordinary @person\r\n", 220)},
		{"tenTagged", "👥 Cùng với @a, @b, @c, @d, @e, @f, @g, @h, @i, @j"},
		{"delimiterFlood", "👥 Cùng với " + strings.Repeat(",", 4900)},
	} {
		b.Run(tc.name, func(b *testing.B) {
			b.ReportAllocs()
			for i := 0; i < b.N; i++ {
				taggedUsernames(tc.content)
			}
		})
	}
}
