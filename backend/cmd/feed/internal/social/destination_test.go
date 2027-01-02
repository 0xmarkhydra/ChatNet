package social

import (
	"reflect"
	"slices"
	"strings"
	"testing"
)

func TestNormalizeCreatePostDestinationPolicy(t *testing.T) {
	community, zero := int64(7), int64(0)
	empty := []string{}
	const topicError = "invalid topics: maximum 5 topics, 80 characters each"
	const visibilityError = "invalid post visibility or background"
	cases := []struct {
		name       string
		topics     []string
		legacy     string
		visibility string
		background string
		community  *int64
		want       PostDestination
		wantErr    string
	}{
		{name: "default public", want: PostDestination{empty, empty, "public"}},
		{name: "legacy topic", legacy: "# Travel", want: PostDestination{[]string{"Travel"}, []string{"travel"}, "public"}},
		{name: "explicit empty ignores legacy", topics: empty, legacy: "Travel", visibility: "friends", want: PostDestination{empty, empty, "friends"}},
		{name: "explicit topics ignore legacy", topics: []string{" # Travel ", "travel", "Food"}, legacy: "Old", background: "blue", want: PostDestination{[]string{"Travel", "Food"}, []string{"travel", "food"}, "public"}},
		{name: "private personal post", visibility: "private", background: "night", want: PostDestination{empty, empty, "private"}},
		{name: "community defaults to private", community: &community, want: PostDestination{empty, empty, "private"}},
		{name: "community friends input remains private", visibility: "friends", community: &community, want: PostDestination{empty, empty, "private"}},
		{name: "topic with community", topics: []string{"Travel"}, community: &community, wantErr: topicError},
		{name: "legacy topic with community", legacy: "Travel", community: &community, wantErr: topicError},
		{name: "topic requires public", topics: []string{"Travel"}, visibility: "friends", wantErr: "topic posts must be public"},
		{name: "zero community", community: &zero, wantErr: "invalid community id"},
		{name: "invalid visibility", visibility: "unknown", wantErr: visibilityError},
		{name: "invalid background", background: "unknown", wantErr: visibilityError},
		{name: "invalid topic", topics: []string{"##"}, wantErr: topicError},
		{name: "six topics", topics: []string{"1", "2", "3", "4", "5", "6"}, wantErr: topicError},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			before := slices.Clone(tc.topics)
			got, err := NormalizePostDestination(tc.topics, tc.legacy, tc.visibility, tc.background, tc.community)
			if tc.wantErr != "" {
				if err == nil || err.Error() != tc.wantErr || !reflect.DeepEqual(got, PostDestination{}) {
					t.Fatalf("expected rejected destination: got %+v, %v", got, err)
				}
			} else if err != nil || !reflect.DeepEqual(got, tc.want) {
				t.Fatalf("destination=%+v error=%v, want %+v", got, err, tc.want)
			}
			if !reflect.DeepEqual(tc.topics, before) {
				t.Fatal("input topics changed")
			}
		})
	}
}

func TestNormalizeTopic(t *testing.T) {
	for _, tc := range []struct{ input, want string }{
		{"  # Flutter   Dev  ", "flutter dev"},
		{"FLUTTER dev", "flutter dev"},
		{"  # Công nghệ ", "công nghệ"},
		{"##", ""},
	} {
		if got := NormalizeTopic(tc.input); got != tc.want {
			t.Errorf("NormalizeTopic(%q)=%q want %q", tc.input, got, tc.want)
		}
	}
	if ValidTopic(strings.Repeat("a", 81)) || ValidTopic("a\x00b") {
		t.Fatal("invalid topic accepted")
	}
}

func TestNormalizeTopics(t *testing.T) {
	names, keys, ok := NormalizeTopics([]string{"# Flutter", "flutter", "AI", " Công nghệ "})
	if !ok || strings.Join(names, ",") != "Flutter,AI,Công nghệ" || strings.Join(keys, ",") != "flutter,ai,công nghệ" {
		t.Fatalf("unexpected topics %v %v %v", names, keys, ok)
	}
	for _, invalid := range [][]string{{"##"}, {strings.Repeat("a", 81)}, {"1", "2", "3", "4", "5", "6"}} {
		if _, _, ok := NormalizeTopics(invalid); ok {
			t.Fatalf("accepted invalid topics %v", invalid)
		}
	}
}

func TestNormalizeTopicsCanonicalKey(t *testing.T) {
	// Unicode whitespace can disappear during display-name normalization.
	// A normalized topic must still have a non-empty canonical key.
	for _, topic := range []string{"#\u00a0#", "#\u2003##"} {
		if _, _, ok := NormalizeTopics([]string{topic}); ok {
			t.Fatal("accepted a topic without a canonical key")
		}
	}
	if !ValidTopic("") {
		t.Fatal("empty discovery filter must still be accepted")
	}
	names, keys, ok := NormalizeTopics([]string{"#\u00a0# Travel", "travel"})
	if !ok || len(names) != 1 || len(keys) != 1 || names[0] != "# Travel" || keys[0] != "travel" {
		t.Fatalf("valid Unicode topic changed: %v %v %v", names, keys, ok)
	}
}

func TestFeedVisibilityAndBackgroundValidation(t *testing.T) {
	for _, v := range []string{"public", "friends", "private"} {
		if !ValidVisibility(v) {
			t.Errorf("expected visibility %q", v)
		}
	}
	for _, v := range []string{"", "PUBLIC", "everyone", "public; DROP TABLE posts"} {
		if ValidVisibility(v) {
			t.Errorf("unexpected visibility %q", v)
		}
	}
	for _, v := range []string{"", "violet", "blue", "sunset", "mint", "night"} {
		if !ValidBackground(v) {
			t.Errorf("expected background %q", v)
		}
	}
	for _, v := range []string{"black", "url(javascript:)", "../../root"} {
		if ValidBackground(v) {
			t.Errorf("unexpected background %q", v)
		}
	}
}
