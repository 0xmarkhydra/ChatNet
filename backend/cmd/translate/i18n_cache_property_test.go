package main

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"reflect"
	"sort"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/redis/go-redis/v9"
)

func TestUIBundleCacheKeyFraming(t *testing.T) {
	cases := [][2]uiBundleRequest{
		{
			{Locale: "en", Version: "v1", Messages: map[string]string{"a": "b\x00c"}},
			{Locale: "en", Version: "v1", Messages: map[string]string{"a\x00b": "c"}},
		},
		{
			{Locale: "en", Version: "v1", Messages: map[string]string{"a": "x\x00a\x00y"}},
			{Locale: "en", Version: "v1\x00a\x00x", Messages: map[string]string{"a": "y"}},
		},
		{
			{Locale: "en", Version: "v1", Messages: map[string]string{"a": "text"}},
			{Locale: "ja", Version: "v1", Messages: map[string]string{"a": "text"}},
		},
		{
			{Locale: "en", Version: "v1", Messages: map[string]string{"a": "text"}},
			{Locale: "en", Version: "v2", Messages: map[string]string{"a": "text"}},
		},
	}
	for i, pair := range cases {
		a, err := normalizeUIBundleRequest(pair[0])
		if err != nil {
			t.Fatal(err)
		}
		b, err := normalizeUIBundleRequest(pair[1])
		if err != nil {
			t.Fatal(err)
		}
		if uiBundleCacheKey(a) == uiBundleCacheKey(b) {
			t.Errorf("different valid bundles share cache key: case %d", i)
		}
	}
}

func TestUIBundleCacheIntegrityIntegration(t *testing.T) {
	addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if addr == "" {
		t.Skip("isolated Redis required")
	}
	ctx := context.Background()
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err := rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	s := &server{redis: rdb}
	version := "v-" + uuid.NewString()[:8]
	a := uiBundleRequest{Locale: "en", Version: version, Messages: map[string]string{"a": "b\x00c"}}
	b := uiBundleRequest{Locale: "en", Version: version, Messages: map[string]string{"a\x00b": "c"}}
	c := uiBundleRequest{Locale: "en", Version: version, Messages: map[string]string{"a": "x\x00a\x00y"}}
	d := uiBundleRequest{Locale: "en", Version: version + "\x00a\x00x", Messages: map[string]string{"a": "y"}}
	keys := []string{}
	defer func() {
		if len(keys) > 0 {
			if err := rdb.Del(ctx, keys...).Err(); err != nil {
				t.Error(err)
			}
		}
	}()
	put := func(body uiBundleRequest, value string) {
		t.Helper()
		key := uiBundleCacheKey(body)
		keys = append(keys, key)
		if err := rdb.Set(ctx, key, value, time.Minute).Err(); err != nil {
			t.Fatal(err)
		}
	}
	check := func(name string, body uiBundleRequest, status int, want map[string]string) {
		t.Helper()
		raw, err := json.Marshal(body)
		if err != nil {
			t.Fatal(err)
		}
		w := httptest.NewRecorder()
		s.translateUIBundle(w, httptest.NewRequest(http.MethodPost, "/api/i18n/bundle", bytes.NewReader(raw)))
		if w.Code != status {
			t.Errorf("%s: status=%d want=%d", name, w.Code, status)
			return
		}
		if w.Header().Get("Cache-Control") != "no-store" {
			t.Errorf("%s: missing header", name)
		}
		if want != nil {
			var response uiBundleResponse
			if err = json.Unmarshal(w.Body.Bytes(), &response); err != nil || !reflect.DeepEqual(response.Messages, want) {
				t.Errorf("%s: incorrect keys or values", name)
			}
			if body.Locale != "vi" && response.Cache != "hit" {
				t.Errorf("%s: expected cache hit", name)
			}
		}
	}
	legacy := "chatnet:i18n:" + a.Locale + ":" + fmt.Sprintf("%x", sha256.Sum256([]byte(a.Locale+"\x00"+a.Version+"\x00a\x00b\x00c")))
	keys = append(keys, legacy)
	if err := rdb.Set(ctx, legacy, `{"a":"legacy ambiguous cache"}`, time.Minute).Err(); err != nil {
		t.Fatal(err)
	}
	check("legacy ambiguous cache must miss", a, 503, nil)
	if cached, err := rdb.Get(ctx, legacy).Result(); err != nil || cached != `{"a":"legacy ambiguous cache"}` {
		t.Fatal("legacy entry unexpectedly modified")
	}
	put(a, `{"a":"fixture translation A"}`)
	check("correct hit", a, 200, map[string]string{"a": "fixture translation A"})
	check("collision different keys must miss", b, 503, nil)
	put(c, `{"a":"fixture translation C"}`)
	check("collision same keys must miss", d, 503, nil)
	put(a, `{"wrong":"wrong fixture"}`)
	check("same count wrong keys must miss", a, 503, nil)
	put(a, `{"a":123}`)
	check("wrong value type must miss", a, 503, nil)
	put(a, `{"a":null}`)
	check("null value must miss", a, 503, nil)
	put(a, `{"a":"  "}`)
	check("blank value must miss", a, 503, nil)
	put(a, `{"a":"fixture","extra":"extra"}`)
	check("extra key must miss", a, 503, nil)
	put(a, `{"a":"fixture translation A"}`)
	check("restored hit", a, 200, map[string]string{"a": "fixture translation A"})
	check("source locale independent", uiBundleRequest{Locale: "vi", Version: version, Messages: a.Messages}, 200, a.Messages)
}

var uiBundleCacheKeySink string

func BenchmarkUIBundleCacheKeyFraming(b *testing.B) {
	for _, n := range []int{1, 40, 160} {
		msg := make(map[string]string, n)
		for i := range n {
			msg[fmt.Sprintf("settings.label.%03d", i)] = strings.Repeat("nội dung ", 8)
		}
		body := uiBundleRequest{Locale: "ja", Version: "v1", Messages: msg}
		b.Run(fmt.Sprintf("messages%d", n), func(b *testing.B) {
			b.ReportAllocs()
			for range b.N {
				uiBundleCacheKeySink = uiBundleCacheKey(body)
			}
		})
	}
}

// Test oracle uses independent buffered framing, rather than the streaming production hash.
func referenceUIBundleCacheKey(body uiBundleRequest) string {
	var buf bytes.Buffer
	part := func(v string) {
		_ = binary.Write(&buf, binary.BigEndian, uint64(len(v)))
		buf.WriteString(v)
	}
	part(body.Locale)
	part(body.Version)
	keys := make([]string, 0, len(body.Messages))
	for key := range body.Messages {
		keys = append(keys, key)
	}
	sort.Strings(keys)
	for _, key := range keys {
		part(key)
		part(body.Messages[key])
	}
	sum := sha256.Sum256(buf.Bytes())
	return "chatnet:i18n:v2:" + body.Locale + ":" + hex.EncodeToString(sum[:])
}

func TestUIBundleCacheKeyChunkBoundaries(t *testing.T) {
	for _, n := range []int{0, 1, 159, 160, 161} {
		for _, length := range []int{0, 1, 503, 504, 505, 511, 512, 513, 1024, 2048, 32768} {
			messages := make(map[string]string, n)
			for i := range n {
				messages[fmt.Sprintf("message.%d", i)] = strings.Repeat("x", i%5)
			}
			if n > 0 {
				messages["message.0"] = strings.Repeat("\x00", length)
			}
			body := uiBundleRequest{Locale: "ja", Version: "version", Messages: messages}
			want := referenceUIBundleCacheKey(body)
			for range 3 {
				if got := uiBundleCacheKey(body); got != want {
					t.Fatalf("framing mismatch n=%d length=%d", n, length)
				}
			}
		}
	}
}

func FuzzUIBundleCacheKeyFraming(f *testing.F) {
	for _, seed := range [][4]string{
		{"en", "v1", "a", "b"},
		{"en", "v1", "a\x00b", "c"},
		{"en", "v1\x00a\x00x", "a", "y"},
		{"ja", "v2", "通知", "旅行"},
		{"vi", "v3", "", ""},
		{"en", "v1", "x", "\xff"},
	} {
		f.Add(seed[0], seed[1], seed[2], seed[3])
	}
	f.Add("ja", "v1", "chunk", strings.Repeat("x", 505))
	f.Add("en", strings.Repeat("v", 1025), "k", strings.Repeat("\x00", 2048))
	f.Fuzz(func(t *testing.T, locale, version, key, value string) {
		body := uiBundleRequest{Locale: locale, Version: version, Messages: map[string]string{key: value, "fixed": "fixture"}}
		got, want := uiBundleCacheKey(body), referenceUIBundleCacheKey(body)
		if got != want {
			t.Fatal("framing oracle mismatch")
		}
		// Independently vary one tuple component; identical cache hash would be a collision.
		mutations := []uiBundleRequest{
			{Locale: locale + "\x00", Version: version, Messages: body.Messages},
			{Locale: locale, Version: version + "\x00", Messages: body.Messages},
			{Locale: locale, Version: version, Messages: map[string]string{key: value + "\x00", "fixed": "fixture"}},
		}
		for _, m := range mutations {
			if !reflect.DeepEqual(m, body) && uiBundleCacheKey(m) == got {
				t.Fatal("distinct tuple collides")
			}
			if uiBundleCacheKey(m) != referenceUIBundleCacheKey(m) {
				t.Fatal("mutation oracle mismatch")
			}
		}
	})
}
