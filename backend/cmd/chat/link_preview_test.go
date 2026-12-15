package main

import (
	"fmt"
	"net"
	"net/url"
	"strings"
	"testing"
	"unicode/utf8"
)

func TestLinkPreviewURLSafety(t *testing.T) {
	tests := []struct {
		raw     string
		allowed bool
	}{
		{"https://plane.codelocal.cloud/", true},
		{"https://example.com/blog", true},
		{"http://localhost/admin", false},
		{"https://localhost./", false},
		{"http://127.0.0.1:80/", false},
		{"http://[::1]/", false},
		{"http://server.internal/", false},
		{"https://example.com:8080/", false},
		{"https://user:password@example.com/", false},
		{"file:///etc/passwd", false},
	}
	for _, tt := range tests {
		t.Run(tt.raw, func(t *testing.T) {
			u, err := url.Parse(tt.raw)
			if err != nil {
				t.Fatal(err)
			}
			if got := validPreviewURL(u); got != tt.allowed {
				t.Fatalf("validPreviewURL(%q) = %v; want %v", tt.raw, got, tt.allowed)
			}
		})
	}
}

func TestLinkPreviewBlockedIPs(t *testing.T) {
	for _, ip := range []string{"127.0.0.1", "10.0.0.2", "169.254.169.254", "100.64.1.1", "203.0.113.1", "::1", "fc00::1", "2001:db8::1"} {
		if publicPreviewIP(net.ParseIP(ip)) {
			t.Errorf("restricted IP was allowed: %s", ip)
		}
	}
	for _, ip := range []string{"8.8.8.8", "1.1.1.1", "2606:4700:4700::1111"} {
		if !publicPreviewIP(net.ParseIP(ip)) {
			t.Errorf("public IP was rejected: %s", ip)
		}
	}
}

func TestParseLinkPreviewOpenGraph(t *testing.T) {
	page, _ := url.Parse("https://example.com/posts/123")
	html := `<!doctype html><html><head>
	<title>Fallback title</title>
	<meta property="og:title" content="Bài viết minh họa">
	<meta property="og:description" content="Mô tả ngắn &amp; hữu ích">
	<meta property="og:image" content="/covers/123.jpg">
	<meta property="og:site_name" content="Example">
	</head><body>Content</body></html>`
	got := parseLinkPreview(strings.NewReader(html), page)
	if got.Title != "Bài viết minh họa" || got.Description != "Mô tả ngắn & hữu ích" {
		t.Errorf("incorrect text metadata: %+v", got)
	}
	if got.Image != "https://example.com/covers/123.jpg" || got.SiteName != "Example" {
		t.Errorf("incorrect image/site metadata: %+v", got)
	}
}

func TestParseLinkPreviewFallback(t *testing.T) {
	page, _ := url.Parse("https://example.com")
	got := parseLinkPreview(strings.NewReader(`<head><title> Trang đơn giản </title><meta name="description" content="Nội dung"></head>`), page)
	if got.Title != "Trang đơn giản" || got.Description != "Nội dung" {
		t.Errorf("expected HTML title/description fallback, got: %+v", got)
	}
}

// clippedPreviewTextLegacy is the previous implementation for output parity.
func clippedPreviewTextLegacy(text string, maxRunes int) string {
	text = strings.Join(strings.Fields(text), " ")
	if utf8.RuneCountInString(text) <= maxRunes {
		return text
	}
	return string([]rune(text)[:maxRunes]) + "…"
}

func TestClippedPreviewTextParity(t *testing.T) {
	inputs := []string{
		"", "  \t\n", " exact  boundary ", "e\u0301 and \U0001f30d",
		"one\u00a0two\r\nthree\t", "\xff\xfeA", "first\xff\xff second",
		"\xef\xbf\xbd already replaced", "valid\xff\xfe \U0001f30d",
		strings.Repeat("ascii ", 1000), strings.Repeat("\U0001f30d\u0301 ", 500),
	}
	limits := []int{-2, -1, 0, 1, 2, 3, 5, 70, 180, 360}
	invoke := func(f func(string, int) string, in string, limit int) (out, failure string) {
		defer func() {
			if p := recover(); p != nil {
				failure = fmt.Sprint(p)
			}
		}()
		return f(in, limit), ""
	}
	for _, in := range inputs {
		for _, limit := range append(limits, utf8.RuneCountInString(strings.Join(strings.Fields(in), " "))) {
			got, gotPanic := invoke(clippedPreviewText, in, limit)
			want, wantPanic := invoke(clippedPreviewTextLegacy, in, limit)
			if got != want || gotPanic != wantPanic {
				t.Fatalf("limit %d (%d input bytes): got %q / %q, want %q / %q", limit, len(in), got, gotPanic, want, wantPanic)
			}
		}
	}
}

func BenchmarkClippedPreviewText(b *testing.B) {
	for _, tc := range []struct{ name, text string }{
		{"shortASCII", "  A short link title  "},
		{"longASCIIWord", strings.Repeat("a", 8192)},
		{"longASCIIWords", strings.Repeat("preview paragraph ", 440)},
		{"longMultibyte", strings.Repeat("Cafe\u0301 \U0001f30d ", 840)},
	} {
		b.Run(tc.name, func(b *testing.B) {
			b.ReportAllocs()
			for i := 0; i < b.N; i++ {
				clippedPreviewText(tc.text, 180)
			}
		})
	}
}
