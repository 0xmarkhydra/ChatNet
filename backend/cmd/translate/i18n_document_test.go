package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strconv"
	"strings"
	"sync/atomic"
	"testing"
	"testing/iotest"
	"time"

	"chatnet/internal/authx"
	"github.com/google/uuid"
	"github.com/redis/go-redis/v9"
)

const sourceUIBundleDocument = `{"locale":"vi","version":"v1","messages":{"button":"fixture"}}`

func uiBundleDocumentRequest(s *server, raw string) *httptest.ResponseRecorder {
	w := httptest.NewRecorder()
	s.translateUIBundle(w, httptest.NewRequest(http.MethodPost, "/api/i18n/bundle", strings.NewReader(raw)))
	return w
}

func TestUIBundleStrictDocument(t *testing.T) {
	s := &server{}
	for _, tc := range []struct {
		name, raw string
		want      int
	}{
		{"valid", sourceUIBundleDocument, 200},
		{"legal whitespace", sourceUIBundleDocument + " \n\r\t", 200},
		{"exact limit", sourceUIBundleDocument + strings.Repeat(" ", 32768-len(sourceUIBundleDocument)), 200},
		{"second object", sourceUIBundleDocument + `{}`, 400},
		{"second null", sourceUIBundleDocument + " null", 400},
		{"second array", sourceUIBundleDocument + " []", 400},
		{"garbage", sourceUIBundleDocument + " trailing", 400},
		{"formfeed", sourceUIBundleDocument + "\f", 400},
		{"nul", sourceUIBundleDocument + "\x00", 400},
		{"BOM", sourceUIBundleDocument + "\ufeff", 400},
		{"over limit whitespace", sourceUIBundleDocument + strings.Repeat(" ", 32769-len(sourceUIBundleDocument)), 400},
		{"over limit second object", sourceUIBundleDocument + strings.Repeat(" ", 32768-len(sourceUIBundleDocument)) + `{}`, 400},
		{"empty", "", 400},
		{"truncated", sourceUIBundleDocument[:len(sourceUIBundleDocument)-1], 400},
		{"unknown field", `{"locale":"vi","version":"v1","messages":{"button":"fixture"},"extra":true}`, 400},
		{"wrong type", `{"locale":"vi","version":"v1","messages":{"button":12}}`, 400},
	} {
		t.Run(tc.name, func(t *testing.T) {
			w := uiBundleDocumentRequest(s, tc.raw)
			if w.Code != tc.want {
				t.Fatalf("status=%d want=%d", w.Code, tc.want)
			}
			if w.Header().Get("Cache-Control") != "no-store" {
				t.Fatal("missing cache header")
			}
		})
	}
}

func TestUIBundleStrictUnknownLength(t *testing.T) {
	s := &server{}
	for _, tc := range []struct{ n, want int }{{32768, 200}, {32769, 400}} {
		raw := sourceUIBundleDocument + strings.Repeat(" ", tc.n-len(sourceUIBundleDocument))
		r := httptest.NewRequest(http.MethodPost, "/api/i18n/bundle", strings.NewReader(raw))
		r.ContentLength = -1
		w := httptest.NewRecorder()
		s.translateUIBundle(w, r)
		if w.Code != tc.want {
			t.Errorf("unknown length %d: status=%d want=%d", tc.n, w.Code, tc.want)
		}
	}
	for _, n := range []int{0, 511, 512, 513, 1024, 8192} {
		raw := sourceUIBundleDocument + strings.Repeat(" ", n) + "{}"
		r := httptest.NewRequest(http.MethodPost, "/api/i18n/bundle", iotest.OneByteReader(strings.NewReader(raw)))
		r.ContentLength = -1
		w := httptest.NewRecorder()
		s.translateUIBundle(w, r)
		if w.Code != 400 {
			t.Errorf("fragmented trailing object after %d bytes: status=%d", n, w.Code)
		}
	}
}

type uiDocumentRedisHook struct {
	calls atomic.Int64
	fail  bool
}

func (h *uiDocumentRedisHook) DialHook(next redis.DialHook) redis.DialHook { return next }
func (h *uiDocumentRedisHook) ProcessHook(next redis.ProcessHook) redis.ProcessHook {
	return func(ctx context.Context, cmd redis.Cmder) error {
		h.calls.Add(1)
		if h.fail {
			return errors.New("fixture redis unavailable")
		}
		return next(ctx, cmd)
	}
}
func (h *uiDocumentRedisHook) ProcessPipelineHook(next redis.ProcessPipelineHook) redis.ProcessPipelineHook {
	return func(ctx context.Context, cmds []redis.Cmder) error {
		h.calls.Add(int64(len(cmds)))
		if h.fail {
			return errors.New("fixture redis unavailable")
		}
		return next(ctx, cmds)
	}
}

func TestUIBundleStrictDocumentRedisIntegration(t *testing.T) {
	addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if addr == "" {
		t.Skip("isolated Redis required")
	}
	ctx := context.Background()
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	hook := &uiDocumentRedisHook{}
	rdb.AddHook(hook)
	if err := rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	var calls atomic.Int32
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls.Add(1)
		_ = json.NewEncoder(w).Encode(map[string]string{"output_text": `{"button":"fixture translation"}`})
	}))
	defer upstream.Close()
	s := &server{redis: rdb, ai: openAIProvider{apiKey: "fixture", baseURL: upstream.URL, model: "fixture", apiStyle: "responses", authHeader: "Authorization", authScheme: "Bearer", client: upstream.Client()}}
	hit := uiBundleRequest{Locale: "en", Version: "v-" + uuid.NewString()[:8], Messages: map[string]string{"button": "fixture"}}
	miss := hit
	miss.Version += "-miss"
	hitKey, missKey := uiBundleCacheKey(hit), uiBundleCacheKey(miss)
	user := time.Now().UnixNano()
	token, err := authx.Sign("ui-document-test", user, "fixture", "fixture")
	if err != nil {
		t.Fatal(err)
	}
	handler := authx.Middleware("ui-document-test", http.HandlerFunc(s.translateUIBundle))
	keys := []string{hitKey, missKey}
	bucket := time.Now().Unix() / 60
	for _, b := range []int64{bucket - 1, bucket, bucket + 1} {
		keys = append(keys, fmt.Sprintf("chatnet:rate:translate:bundle:%d:%d", b, user))
	}
	defer rdb.Del(ctx, keys...)
	if err := rdb.Set(ctx, hitKey, `{"button":"cached fixture"}`, time.Minute).Err(); err != nil {
		t.Fatal(err)
	}
	for _, body := range []uiBundleRequest{hit, miss} {
		raw, _ := json.Marshal(body)
		for _, suffix := range []string{`{}`, " trailing", strings.Repeat(" ", 32769-len(raw))} {
			before, providerBefore := hook.calls.Load(), calls.Load()
			r := httptest.NewRequest(http.MethodPost, "/api/i18n/bundle", strings.NewReader(string(raw)+suffix))
			r.Header.Set("Authorization", "Bearer "+token)
			w := httptest.NewRecorder()
			handler.ServeHTTP(w, r)
			if w.Code != 400 {
				t.Errorf("invalid document status=%d want=400", w.Code)
			}
			if delta := hook.calls.Load() - before; delta != 0 {
				t.Errorf("invalid document made %d Redis commands", delta)
			}
			if calls.Load() != providerBefore {
				t.Error("invalid document reached fake upstream")
			}
		}
	}
}

func FuzzUIBundleDocumentSuffix(f *testing.F) {
	for _, s := range []string{"", " ", "\n\r\t", "{}", " null", "\x00", "\ufeff", "garbage", strings.Repeat(" ", 32768-len(sourceUIBundleDocument)), strings.Repeat(" ", 32769-len(sourceUIBundleDocument))} {
		f.Add(s)
	}
	f.Fuzz(func(t *testing.T, suffix string) {
		want := 400
		if len(sourceUIBundleDocument)+len(suffix) <= 32768 && strings.Trim(suffix, " \n\r\t") == "" {
			want = 200
		}
		w := uiBundleDocumentRequest(&server{}, sourceUIBundleDocument+suffix)
		if w.Code != want {
			t.Fatalf("document grammar status=%d want=%d", w.Code, want)
		}
	})
}

func FuzzUIBundleDocumentGrammar(f *testing.F) {
	for _, s := range []string{"", "null", "{}", sourceUIBundleDocument, sourceUIBundleDocument + "{}", `{"locale":"EN","version":"v1","messages":{"a":"b"}}`, `{"locale":"vi","version":"v1","messages":{"a":"b"},"bad":1}`} {
		f.Add(s)
	}
	f.Fuzz(func(t *testing.T, raw string) {
		want := 400
		// Independent whole-document syntax and byte budget. Reuse the existing normalization contract.
		if len(raw) <= 32768 && json.Valid([]byte(raw)) {
			dec := json.NewDecoder(strings.NewReader(raw))
			dec.DisallowUnknownFields()
			var b uiBundleRequest
			if dec.Decode(&b) == nil {
				if n, err := normalizeUIBundleRequest(b); err == nil {
					want = 503
					if n.Locale == "vi" {
						want = 200
					}
				}
			}
		}
		if w := uiBundleDocumentRequest(&server{}, raw); w.Code != want {
			t.Fatalf("document status=%d want=%d", w.Code, want)
		}
	})
}

func TestUIBundleProviderResponses(t *testing.T) {
	for _, tc := range []struct {
		name   string
		status int
		output string
		want   int
	}{
		{"success", 200, `{"button":"translated"}`, 200},
		{"invalid translation object", 200, "not JSON", 502},
		{"upstream quota", 429, "ignored", 429},
		{"upstream failure", 500, "ignored", 502},
	} {
		t.Run(tc.name, func(t *testing.T) {
			var calls atomic.Int32
			upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				calls.Add(1)
				w.WriteHeader(tc.status)
				_ = json.NewEncoder(w).Encode(map[string]string{"output_text": tc.output})
			}))
			defer upstream.Close()
			s := &server{ai: openAIProvider{apiKey: "fixture", baseURL: upstream.URL, model: "fixture", apiStyle: "responses", authHeader: "Authorization", authScheme: "Bearer", client: upstream.Client()}}
			raw := strings.Replace(sourceUIBundleDocument, `"vi"`, `"en"`, 1)
			w := uiBundleDocumentRequest(s, raw)
			if w.Code != tc.want || calls.Load() != 1 {
				t.Fatalf("status=%d calls=%d want=%d/1", w.Code, calls.Load(), tc.want)
			}
			if (w.Header().Get("Retry-After") != "") != (tc.want == 429) {
				t.Fatal("wrong retry hint")
			}
		})
	}
}

func TestUIBundleCacheQuotaIntegration(t *testing.T) {
	addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if addr == "" {
		t.Skip("isolated Redis required")
	}
	ctx := context.Background()
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	var calls atomic.Int32
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls.Add(1)
		_ = json.NewEncoder(w).Encode(map[string]string{"output_text": `{"button":"fixture translation"}`})
	}))
	defer upstream.Close()
	s := &server{redis: rdb, ai: openAIProvider{apiKey: "fixture", baseURL: upstream.URL, model: "fixture", apiStyle: "responses", authHeader: "Authorization", authScheme: "Bearer", client: upstream.Client()}}
	user := time.Now().UnixNano()
	token, err := authx.Sign("ui-document-test", user, "fixture", "fixture")
	if err != nil {
		t.Fatal(err)
	}
	handler := authx.Middleware("ui-document-test", http.HandlerFunc(s.translateUIBundle))
	call := func(body uiBundleRequest) *httptest.ResponseRecorder {
		t.Helper()
		raw, _ := json.Marshal(body)
		r := httptest.NewRequest(http.MethodPost, "/api/i18n/bundle", bytes.NewReader(raw))
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, r)
		return w
	}
	body := uiBundleRequest{Locale: "en", Version: "v-" + uuid.NewString()[:8], Messages: map[string]string{"button": "fixture"}}
	key := uiBundleCacheKey(body)
	miss := body
	miss.Version += "-miss"
	missKey := uiBundleCacheKey(miss)
	keys := []string{key, missKey}
	defer func() { _ = rdb.Del(ctx, keys...).Err() }()
	if w := call(body); w.Code != 200 || calls.Load() != 1 {
		t.Fatalf("miss status=%d calls=%d", w.Code, calls.Load())
	}
	var result uiBundleResponse
	if err = json.Unmarshal(call(body).Body.Bytes(), &result); err != nil || result.Cache != "hit" || calls.Load() != 1 {
		t.Fatal("cache hit not reused")
	}
	ttl, err := rdb.TTL(ctx, key).Result()
	if err != nil || ttl < 29*24*time.Hour || ttl > 30*24*time.Hour {
		t.Fatalf("cache TTL=%v err=%v", ttl, err)
	}
	bucket := time.Now().Unix() / 60
	for _, b := range []int64{bucket - 1, bucket, bucket + 1} {
		q := fmt.Sprintf("chatnet:rate:translate:bundle:%d:%s", b, strconv.FormatInt(user, 10))
		keys = append(keys, q)
		if err = rdb.Set(ctx, q, bundleCallsPerMinute, 3*time.Minute).Err(); err != nil {
			t.Fatal(err)
		}
	}
	if w := call(miss); w.Code != 429 || calls.Load() != 1 || w.Header().Get("Retry-After") == "" {
		t.Fatalf("quota status=%d calls=%d", w.Code, calls.Load())
	}
	if w := call(body); w.Code != 200 || calls.Load() != 1 {
		t.Fatalf("cache hit over quota status=%d calls=%d", w.Code, calls.Load())
	}
	// Simulate Redis command failure without touching the fixture service.
	down := redis.NewClient(&redis.Options{Addr: addr})
	defer down.Close()
	down.AddHook(&uiDocumentRedisHook{fail: true})
	s.redis = down
	if w := call(miss); w.Code != 503 || calls.Load() != 1 {
		t.Fatalf("quota outage status=%d calls=%d", w.Code, calls.Load())
	}
}

func BenchmarkUIBundleDocument(b *testing.B) {
	over := sourceUIBundleDocument + strings.Repeat(" ", 32769-len(sourceUIBundleDocument))
	for _, tc := range []struct {
		name, raw string
		unknown   bool
	}{
		{"valid", sourceUIBundleDocument, false},
		{"trailing_object", sourceUIBundleDocument + "{}", false},
		{"over_limit_whitespace", over, false},
		{"over_limit_unknown_length", over, true},
	} {
		b.Run(tc.name, func(b *testing.B) {
			s := &server{}
			b.ReportAllocs()
			for range b.N {
				r := httptest.NewRequest(http.MethodPost, "/api/i18n/bundle", strings.NewReader(tc.raw))
				if tc.unknown {
					r.ContentLength = -1
				}
				w := httptest.NewRecorder()
				s.translateUIBundle(w, r)
			}
		})
	}
}
