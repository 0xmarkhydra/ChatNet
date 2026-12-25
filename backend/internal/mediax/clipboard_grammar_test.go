package mediax

import (
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strconv"
	"strings"
	"testing"
)

// Check the URL syntax independently of the production regular expressions.
func clipboardGrammarOracle(raw string) bool {
	if len(raw) == 0 || len(raw) > 8192 {
		return false
	}
	u, err := url.Parse(raw)
	if err != nil || u.Scheme != "https" || u.User != nil || u.Port() != "" {
		return false
	}
	host := strings.ToLower(u.Hostname())
	if host != "s3-hcm-r2.s3cloud.vn" && !strings.HasSuffix(host, ".s3-hcm-r2.s3cloud.vn") {
		return false
	}
	hex := func(s string, n int) bool {
		if len(s) != n {
			return false
		}
		for i := range len(s) {
			c := s[i]
			if !(c >= '0' && c <= '9' || c >= 'a' && c <= 'f' || c >= 'A' && c <= 'F') {
				return false
			}
		}
		return true
	}
	digits := func(s string, n int) bool {
		if len(s) == 0 || n > 0 && len(s) != n {
			return false
		}
		for i := range len(s) {
			if s[i] < '0' || s[i] > '9' {
				return false
			}
		}
		return true
	}
	params, _ := url.ParseQuery(u.RawQuery)
	if params.Get("X-Amz-Algorithm") != "AWS4-HMAC-SHA256" || !hex(params.Get("X-Amz-Signature"), 64) {
		return false
	}
	parts := strings.Split(u.Path, "/")
	if len(parts) == 8 && parts[1] != "" {
		parts = append(parts[:1:1], parts[2:]...)
	}
	if len(parts) != 7 || parts[0] != "" || parts[1] != "chatnet" || parts[2] != "chat" ||
		!digits(parts[3], 0) || !digits(parts[4], 4) || !digits(parts[5], 2) {
		return false
	}
	file, ext, ok := strings.Cut(parts[6], ".")
	if !ok || !hex(file, 32) {
		return false
	}
	switch ext {
	case "png", "jpg", "jpeg", "webp", "gif", "heic", "heif":
		return true
	}
	return false
}

func TestClipboardURLLengthBoundary(t *testing.T) {
	base := testClipboardImageURL + "&pad="
	exact := base + strings.Repeat("x", 8192-len(base))
	if len(exact) != 8192 || !AllowedClipboardImageURL(exact) || AllowedClipboardImageURL(exact+"x") {
		t.Fatal("clipboard URL length boundary changed")
	}
}

func FuzzClipboardImageURLGrammar(f *testing.F) {
	for _, s := range []string{
		testClipboardImageURL,
		strings.Replace(testClipboardImageURL, "/bucket/", "/", 1),
		strings.Replace(testClipboardImageURL, "/chatnet/chat/", "/chatnet%2Fchat/", 1),
		strings.Replace(testClipboardImageURL, "/chatnet/chat/", "/chatnet%252Fchat/", 1),
		strings.Replace(testClipboardImageURL, "s3-hcm-r2.s3cloud.vn", "other.s3-hcm-r2.s3cloud.vn", 1),
		strings.Replace(testClipboardImageURL, "s3-hcm-r2.s3cloud.vn", "s3-hcm-r2.s3cloud.vn.invalid", 1),
		strings.Replace(testClipboardImageURL, "s3-hcm-r2.s3cloud.vn", "s3-hcm-r2.s3cloud.vn:443", 1),
		strings.Replace(testClipboardImageURL, "s3-hcm-r2.s3cloud.vn", "user@s3-hcm-r2.s3cloud.vn", 1),
		strings.Replace(testClipboardImageURL, ".png?", ".PNG?", 1),
		testClipboardImageURL + "&X-Amz-Signature=invalid",
		"https://127.0.0.1/private",
		"", "https://[::1]/", "https://%zz/",
		testClipboardImageURL + strings.Repeat("a", 8192),
	} {
		f.Add(s)
	}
	f.Fuzz(func(t *testing.T, raw string) {
		got, want := AllowedClipboardImageURL(raw), clipboardGrammarOracle(raw)
		if got != want {
			t.Fatalf("clipboard URL grammar mismatch: got %t want %t", got, want)
		}
	})
}

type syntheticClipboardBody struct {
	left   int64
	fail   bool
	reads  int
	closed bool
}

func (b *syntheticClipboardBody) Read(p []byte) (int, error) {
	b.reads++
	if b.left == 0 {
		if b.fail {
			return 0, errors.New("fixture upstream read failure")
		}
		return 0, io.EOF
	}
	n := int(min(int64(len(p)), b.left))
	for i := range n {
		p[i] = 'x'
	}
	b.left -= int64(n)
	return n, nil
}
func (b *syntheticClipboardBody) Close() error { b.closed = true; return nil }

type countedClipboardWriter struct {
	headers http.Header
	status  int
	n       int64
}

func (w *countedClipboardWriter) Header() http.Header { return w.headers }
func (w *countedClipboardWriter) WriteHeader(status int) {
	if w.status == 0 {
		w.status = status
	}
}
func (w *countedClipboardWriter) Write(p []byte) (int, error) {
	if w.status == 0 {
		w.WriteHeader(200)
	}
	w.n += int64(len(p))
	return len(p), nil
}

func TestClipboardResponseBoundaries(t *testing.T) {
	for _, tc := range []struct {
		name             string
		upStatus         int
		mime             string
		reported, actual int64
		fail             bool
		want             int
		noRead           bool
	}{
		{"max known", 200, "image/png", maxClipboardImageBytes, maxClipboardImageBytes, false, 200, false},
		{"max unknown", 200, "image/jpeg", -1, maxClipboardImageBytes, false, 200, false},
		{"oversize declared", 200, "image/png", maxClipboardImageBytes + 1, 0, false, 413, true},
		{"oversize streamed", 200, "image/png", -1, maxClipboardImageBytes + 1, false, 413, false},
		{"short declared", 200, " IMAGE/WEBP ; charset=binary", 10, 5, false, 200, false},
		{"read error", 200, "image/png", -1, 32, true, 502, false},
		{"invalid type", 200, "image/svg+xml", 10, 10, false, 415, true},
		{"forbidden", 403, "image/png", 5, 5, false, 403, true},
		{"not found", 404, "image/png", 5, 5, false, 404, true},
		{"upstream failure", 500, "image/png", 5, 5, false, 502, true},
		{"redirect refused", 302, "image/png", 5, 5, false, 502, true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			body := &syntheticClipboardBody{left: tc.actual, fail: tc.fail}
			calls := 0
			client := &http.Client{Transport: roundTripFunc(func(r *http.Request) (*http.Response, error) {
				calls++
				if r.URL.String() != testClipboardImageURL || r.Header.Get("Accept") != "image/*" || r.Method != "GET" {
					t.Fatal("unexpected upstream request")
				}
				headers := http.Header{"Content-Type": []string{tc.mime}}
				if tc.upStatus == 302 {
					headers.Set("Location", "https://redirect.example.invalid/")
				}
				return &http.Response{StatusCode: tc.upStatus, Header: headers, Body: body, ContentLength: tc.reported}, nil
			}), CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
			w := &countedClipboardWriter{headers: make(http.Header)}
			req := httptest.NewRequest("GET", "/__chatnet_copy_image?url="+url.QueryEscape(testClipboardImageURL), nil)
			ClipboardImageHandler(client).ServeHTTP(w, req)
			if w.status != tc.want || calls != 1 || !body.closed || tc.noRead && body.reads != 0 {
				t.Fatalf("response status=%d calls=%d closed=%t reads=%d", w.status, calls, body.closed, body.reads)
			}
			if w.headers.Get("Cache-Control") != "private, no-store" || w.headers.Get("Referrer-Policy") != "no-referrer" || w.headers.Get("X-Content-Type-Options") != "nosniff" {
				t.Fatal("security headers lost")
			}
			if w.status == 200 {
				if w.n != tc.actual || w.headers.Get("Content-Length") != strconv.FormatInt(tc.actual, 10) {
					t.Fatalf("wrong body length %d", w.n)
				}
			} else if w.n > 1024 {
				t.Fatal("upstream body exposed in error")
			}
		})
	}
	t.Run("transport failure", func(t *testing.T) {
		client := &http.Client{Transport: roundTripFunc(func(*http.Request) (*http.Response, error) { return nil, errors.New("synthetic upstream failure") })}
		w := httptest.NewRecorder()
		ClipboardImageHandler(client).ServeHTTP(w, httptest.NewRequest("GET", "/__chatnet_copy_image?url="+url.QueryEscape(testClipboardImageURL), nil))
		if w.Code != 502 || strings.Contains(w.Body.String(), "synthetic upstream failure") {
			t.Fatal("transport diagnostic exposed")
		}
	})
}

func BenchmarkClipboardAllowedURL(b *testing.B) {
	for _, tc := range []struct{ name, url string }{
		{"valid", testClipboardImageURL},
		{"escaped", strings.Replace(testClipboardImageURL, "/chatnet/chat/", "/chatnet%2Fchat/", 1)},
		{"invalid-signature", strings.Replace(testClipboardImageURL, strings.Repeat("a", 64), strings.Repeat("g", 64), 1)},
		{"oversized", testClipboardImageURL + strings.Repeat("a", 8192)},
	} {
		b.Run(tc.name, func(b *testing.B) {
			b.ReportAllocs()
			for range b.N {
				_ = AllowedClipboardImageURL(tc.url)
			}
		})
	}
}
