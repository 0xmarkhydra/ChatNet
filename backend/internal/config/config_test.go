package config

import "testing"

func TestEnvTrimsOrFallsBack(t *testing.T) {
	const key = "CHATNET_CONFIG_TEST_FIXTURE"
	for _, tc := range []struct{ value, want string }{{"", "fallback"}, {" \t\r\n ", "fallback"}, {"\u00a0value\u00a0", "value"}, {"  a b  ", "a b"}} {
		t.Setenv(key, tc.value)
		if got := Env(key, "fallback"); got != tc.want {
			t.Fatalf("Env(%q) = %q, want %q", tc.value, got, tc.want)
		}
	}
}
