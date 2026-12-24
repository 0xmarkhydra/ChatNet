package main

import (
	"net/http"
	"net/http/httptest"
	"net/netip"
	"strings"
	"testing"
)

func TestClientIPTrustedProxyChain(t *testing.T) {
	trusted, err := parseTrustedProxies("10.0.0.0/8, 2001:db8:1::/48")
	if err != nil {
		t.Fatal(err)
	}
	cases := []struct {
		name      string
		peer      string
		forwarded []string
		want      string
	}{
		{"direct spoof", "198.51.100.2:1234", []string{"203.0.113.9"}, "198.51.100.2"},
		{"gateway chain", "10.0.0.2:1234", []string{"203.0.113.9, 198.51.100.2, 10.0.0.1"}, "198.51.100.2"},
		{"multiple headers", "10.0.0.2:1234", []string{"203.0.113.9", "198.51.100.2, 10.0.0.1"}, "198.51.100.2"},
		{"IPv6", "[2001:db8:1::2]:1234", []string{"2001:db8:2::1, 2001:db8:1::1"}, "2001:db8:2::1"},
		{"invalid hop", "10.0.0.2:1234", []string{"invalid"}, "10.0.0.2"},
		{"empty hop", "10.0.0.2:1234", []string{"198.51.100.2,"}, "10.0.0.2"},
		{"oversized", "10.0.0.2:1234", []string{strings.Repeat("1", 4097)}, "10.0.0.2"},
		{"too many hops", "10.0.0.2:1234", []string{strings.Repeat("10.0.0.1,", 33)}, "10.0.0.2"},
		{"invalid peer", "unknown", []string{"203.0.113.9"}, "unknown"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			request := httptest.NewRequest(http.MethodPost, "/api/auth/login", nil)
			request.RemoteAddr = tc.peer
			request.Header.Set("X-Real-IP", "203.0.113.99")
			for _, value := range tc.forwarded {
				request.Header.Add("X-Forwarded-For", value)
			}
			if got := clientIP(request, trusted); got != tc.want {
				t.Fatalf("got %q, want %q", got, tc.want)
			}
		})
	}
}

func TestClientIPWithoutTrustedProxies(t *testing.T) {
	for _, tc := range []struct{ name, peer, forwarded, want string }{
		{"loopback gateway", "127.0.0.1:1234", "203.0.113.9, 100.64.0.2", "203.0.113.9"},
		{"private IPv6 gateway", "[fd12::2]:1234", "2001:db8:2::1", "2001:db8:2::1"},
		{"other client", "127.0.0.1:1234", "203.0.113.10", "203.0.113.10"},
		{"no header", "127.0.0.1:1234", "", "127.0.0.1"},
		{"invalid header", "127.0.0.1:1234", "invalid", "127.0.0.1"},
		{"public peer spoof", "198.51.100.2:1234", "203.0.113.9", "198.51.100.2"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			request := httptest.NewRequest(http.MethodPost, "/api/auth/login", nil)
			request.RemoteAddr = tc.peer
			request.Header.Set("X-Forwarded-For", tc.forwarded)
			if got := clientIP(request, nil); got != tc.want {
				t.Fatalf("got %q, want %q", got, tc.want)
			}
		})
	}
}

func TestParseTrustedProxies(t *testing.T) {
	for _, value := range []string{"invalid", "0.0.0.0/0", "::/0", "::ffff:10.0.0.0/104", "10.0.0.0/8,"} {
		if _, err := parseTrustedProxies(value); err == nil {
			t.Errorf("accepted invalid configuration %q", value)
		}
	}
	if prefixes, err := parseTrustedProxies(""); err != nil || len(prefixes) != 0 {
		t.Fatalf("unexpected empty configuration: %v, %v", prefixes, err)
	}
	if got, err := parseTrustedProxies("10.2.3.4/8"); err != nil || got[0] != netip.MustParsePrefix("10.0.0.0/8") {
		t.Fatalf("unexpected normalized prefix: %v, %v", got, err)
	}
}
