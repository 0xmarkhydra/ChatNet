package main

import (
	"context"
	"encoding/binary"
	"fmt"
	"io"
	"net"
	"net/http/httptest"
	"net/url"
	"strings"
	"sync/atomic"
	"testing"
	"time"
	"unicode/utf8"

	"golang.org/x/net/dns/dnsmessage"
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

// The resolver uses an in-memory connection, so neither DNS nor an
// upstream HTTP request can leave the test machine.
func TestLinkPreviewRejectedResolutionAndCapacity(t *testing.T) {
	original := net.DefaultResolver
	var lookups atomic.Int64
	net.DefaultResolver = &net.Resolver{
		PreferGo: true,
		Dial: func(ctx context.Context, network, address string) (net.Conn, error) {
			client, peer := net.Pipe()
			go func() {
				defer peer.Close()
				_ = peer.SetDeadline(time.Now().Add(2 * time.Second))
				var header [2]byte
				if _, err := io.ReadFull(peer, header[:]); err != nil {
					return
				}
				packet := make([]byte, binary.BigEndian.Uint16(header[:]))
				if _, err := io.ReadFull(peer, packet); err != nil {
					return
				}
				var query dnsmessage.Message
				if err := query.Unpack(packet); err != nil || len(query.Questions) != 1 {
					return
				}
				lookups.Add(1)
				question := query.Questions[0]
				response := dnsmessage.Message{
					Header:    dnsmessage.Header{ID: query.ID, Response: true, RecursionAvailable: true},
					Questions: query.Questions,
				}
				if question.Name.String() != "preview-loopback.invalid." {
					response.RCode = dnsmessage.RCodeNameError
				} else {
					h := dnsmessage.ResourceHeader{Name: question.Name, Type: question.Type, Class: dnsmessage.ClassINET, TTL: 1}
					switch question.Type {
					case dnsmessage.TypeA:
						response.Answers = []dnsmessage.Resource{{Header: h, Body: &dnsmessage.AResource{A: [4]byte{127, 0, 0, 2}}}}
					case dnsmessage.TypeAAAA:
						response.Answers = []dnsmessage.Resource{{Header: h, Body: &dnsmessage.AAAAResource{AAAA: [16]byte{15: 1}}}}
					}
				}
				packet, err := response.Pack()
				if err != nil {
					return
				}
				binary.BigEndian.PutUint16(header[:], uint16(len(packet)))
				_, _ = peer.Write(append(header[:], packet...))
			}()
			return client, nil
		},
	}
	defer func() { net.DefaultResolver = original }()
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	conn, err := linkPreviewDial(ctx, "tcp", "preview-loopback.invalid.:443")
	if conn != nil {
		conn.Close()
		t.Fatal("restricted DNS result reached the dialer")
	}
	if err == nil || err.Error() != "link preview host resolves to a restricted address" || lookups.Load() < 1 {
		t.Fatalf("restricted resolution was not rejected: %v", err)
	}
	s := &server{}
	request := func(raw string, status int) *httptest.ResponseRecorder {
		t.Helper()
		r := httptest.NewRequest("GET", "/api/link-preview?url="+url.QueryEscape(raw), nil).WithContext(ctx)
		w := httptest.NewRecorder()
		s.getLinkPreview(w, r)
		if w.Code != status {
			t.Fatalf("preview status=%d want=%d", w.Code, status)
		}
		return w
	}
	if len(linkPreviewSlots) != 0 {
		t.Fatal("preview slots leaked from another test")
	}
	before := lookups.Load()
	for _, raw := range []string{"", "http://127.0.0.1/", "http://[::1]/", "https://preview-loopback.invalid:8080/", "https://user@example.invalid/", "https://example.invalid/" + strings.Repeat("x", 2048)} {
		request(raw, 400)
	}
	for range cap(linkPreviewSlots) {
		linkPreviewSlots <- struct{}{}
	}
	defer func() {
		for len(linkPreviewSlots) > 0 {
			<-linkPreviewSlots
		}
	}()
	request("https://preview-no-address.invalid./", 429)
	request("http://localhost/", 400)
	if lookups.Load() != before || len(linkPreviewSlots) != cap(linkPreviewSlots) {
		t.Fatal("invalid or overloaded request consumed DNS or altered slots")
	}
	for range cap(linkPreviewSlots) {
		<-linkPreviewSlots
	}
	for range 2 {
		w := request("https://preview-no-address.invalid./", 204)
		if w.Body.Len() != 0 || w.Header().Get("Cache-Control") != "" || len(linkPreviewSlots) != 0 {
			t.Fatal("failed preview returned metadata or leaked a slot")
		}
	}
	if lookups.Load() <= before {
		t.Fatal("local DNS error path was not exercised")
	}
}

func TestLinkPreviewImageMetadataSafety(t *testing.T) {
	page, err := url.Parse("https://example.invalid/travel/index")
	if err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct{ raw, want string }{
		{"/image.png", "https://example.invalid/image.png"},
		{"../image.png", "https://example.invalid/image.png"},
		{"//images.example.invalid/cover.png", "https://images.example.invalid/cover.png"},
		{"http://127.0.0.1/cover.png", ""},
		{"http://[::1]/cover.png", ""},
		{"https://server.internal/cover.png", ""},
		{"https://user@example.invalid/cover.png", ""},
		{"https://example.invalid:8080/cover.png", ""},
		{"data:image/png;base64,AA==", ""},
		{"file:///tmp/private.png", ""},
	} {
		got := parseLinkPreview(strings.NewReader(`<head><title>Fixture</title><meta property="og:image" content="`+tc.raw+`"></head><meta property="og:title" content="body override">`), page)
		if got.Title != "Fixture" || got.Image != tc.want {
			t.Fatalf("image metadata: %q got %q want %q, title=%q", tc.raw, got.Image, tc.want, got.Title)
		}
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
