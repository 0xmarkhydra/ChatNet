package objectstore

import (
	"context"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strconv"
	"strings"
	"testing"
	"time"
)

func fixtureClient(t *testing.T, endpoint string, client *http.Client) *Client {
	t.Helper()
	u, err := url.Parse(endpoint)
	if err != nil {
		t.Fatal(err)
	}
	return &Client{endpoint: u, bucket: "fixture", region: "test-region", accessKey: "fixture-access", secretKey: "fixture-only", forcePathStyle: true, http: client, stream: client}
}

func TestStorageReferenceOwnershipBoundaries(t *testing.T) {
	c := fixtureClient(t, "http://127.0.0.1:1", nil)
	for _, tc := range []struct {
		ref        string
		valid, own bool
	}{
		{"s3://fixture/chatnet/chat/12/2026/12/image.jpg", true, true},
		{"s3://fixture/chatnet/chat/123/image.jpg", true, false},
		{"s3://fixture/chatnet/feed/12/image.jpg", true, false},
		{"s3://fixture-other/chatnet/chat/12/image.jpg", false, false},
		{"s3://fixture/other/chat/12/image.jpg", false, false},
		{"s3://fixture/chatnet/chat/12/../13/image.jpg", false, false},
		{"s3://fixture/", false, false},
		{"https://fixture/chatnet/chat/12/image.jpg", false, false},
		{"s3://fixture/chatnet/chat/12", true, false},
		{"s3://fixture/chatnet/chat/12/%2e%2e.jpg", true, true},
	} {
		t.Run(tc.ref, func(t *testing.T) {
			_, valid := c.keyFromRef(tc.ref)
			if valid != tc.valid || c.Owns(tc.ref, "chat", 12) != tc.own {
				t.Fatalf("unexpected reference or ownership result")
			}
		})
	}
	if (*Client)(nil).Owns("s3://fixture/chatnet/chat/12/a.jpg", "chat", 12) {
		t.Fatal("unconfigured client authorized a reference")
	}
}

func TestPresignedURLScopesAndExpiry(t *testing.T) {
	c := fixtureClient(t, "http://127.0.0.1:1/storage", nil)
	for _, scope := range []string{"chat", "feed", "story", "profile", "travel-document"} {
		t.Run(scope, func(t *testing.T) {
			a, err := c.PresignPut(scope, 12, "../../PHOTO.JPG", 10*time.Minute)
			if err != nil {
				t.Fatal(err)
			}
			if !c.Owns(a.StorageRef, scope, 12) || c.Owns(a.StorageRef, scope, 123) || !strings.HasSuffix(a.Key, ".jpg") || strings.Contains(a.Key, "PHOTO") {
				t.Fatal("unexpected generated key scope or extension")
			}
			b, err := c.PresignPut(scope, 12, "PHOTO.JPG", 10*time.Minute)
			if err != nil || a.StorageRef == b.StorageRef {
				t.Fatal("upload keys are not distinct")
			}
			u, err := url.Parse(a.UploadURL)
			if err != nil || u.Host != "127.0.0.1:1" || u.Path != "/storage/fixture/"+a.Key || u.Query().Get("X-Amz-Algorithm") != "AWS4-HMAC-SHA256" || len(u.Query().Get("X-Amz-Signature")) != 64 {
				t.Fatal("unexpected signature URL")
			}
		})
	}
	for _, tc := range []struct {
		scope, name string
		user        int64
	}{{"invalid", "a.jpg", 1}, {"chat", "a.jpg", 0}, {"chat", "a.abcdefghijklmn", 1}, {"chat", "a.图", 1}} {
		if _, err := c.PresignPut(tc.scope, tc.user, tc.name, time.Minute); err == nil {
			t.Error("accepted invalid scope, user, or extension")
		}
	}
	for _, tc := range []struct {
		ttl      time.Duration
		min, max int
	}{{0, 3590, 3600}, {-time.Second, 3590, 3600}, {time.Millisecond, 1, 1}, {30 * 24 * time.Hour, 604800, 604800}} {
		link, err := c.SignedGetURL("s3://fixture/chatnet/chat/12/a b%2e.jpg", tc.ttl)
		if err != nil {
			t.Fatal(err)
		}
		u, err := url.Parse(link)
		if err != nil {
			t.Fatal(err)
		}
		n, err := strconv.Atoi(u.Query().Get("X-Amz-Expires"))
		if err != nil || n < tc.min || n > tc.max || !strings.Contains(u.EscapedPath(), "a%20b%252e.jpg") {
			t.Fatalf("unexpected expiry or escaped key: %d", n)
		}
	}
	if _, err := c.SignedGetURL("s3://wrong/chatnet/chat/12/a.jpg", time.Minute); err == nil {
		t.Fatal("signed another bucket")
	}
	c.forcePathStyle = false
	link, err := c.SignedGetURL("s3://fixture/chatnet/chat/12/a.jpg", time.Minute)
	if err != nil {
		t.Fatal(err)
	}
	u, err := url.Parse(link)
	if err != nil || u.Host != "fixture.127.0.0.1:1" || u.Path != "/storage/chatnet/chat/12/a.jpg" {
		t.Fatal("unexpected virtual-host URL")
	}
}

func TestObjectStoreHTTPStatusAndRange(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Query().Get("X-Amz-Signature") == "" || !strings.HasPrefix(r.URL.Path, "/fixture/chatnet/chat/12/") {
			w.WriteHeader(http.StatusForbidden)
			return
		}
		if strings.HasSuffix(r.URL.Path, "/missing") {
			w.WriteHeader(http.StatusNotFound)
			return
		}
		if strings.HasSuffix(r.URL.Path, "/rejected") {
			w.WriteHeader(http.StatusForbidden)
			return
		}
		switch r.Method {
		case http.MethodPut:
			body, err := io.ReadAll(r.Body)
			if err != nil || string(body) != "abc" || r.ContentLength != 3 || r.Header.Get("Content-Type") != "text/plain" {
				w.WriteHeader(http.StatusBadRequest)
				return
			}
			w.WriteHeader(http.StatusCreated)
		case http.MethodHead:
			w.Header().Set("Content-Length", "3")
		case http.MethodGet:
			if r.Header.Get("Range") == "bytes=1-2" {
				w.WriteHeader(http.StatusPartialContent)
				_, _ = io.WriteString(w, "bc")
			} else {
				_, _ = io.WriteString(w, "abc")
			}
		case http.MethodDelete:
			w.WriteHeader(http.StatusNoContent)
		default:
			w.WriteHeader(http.StatusMethodNotAllowed)
		}
	}))
	t.Cleanup(server.Close)
	c := fixtureClient(t, server.URL, server.Client())
	ctx := context.Background()
	ref := "s3://fixture/chatnet/chat/12/object"
	if err := c.Put(ctx, ref, "text/plain", 3, strings.NewReader("abc")); err != nil {
		t.Fatal(err)
	}
	if info, err := c.Inspect(ctx, ref); err != nil || info.SizeBytes != 3 || info.ContentType != "application/octet-stream" {
		t.Fatalf("unexpected inspect: %+v %v", info, err)
	}
	for _, tc := range []struct {
		byteRange, body string
		status          int
	}{{"", "abc", 200}, {"bytes=1-2", "bc", 206}} {
		resp, err := c.Open(ctx, ref, tc.byteRange)
		if err != nil {
			t.Fatal(err)
		}
		body, err := io.ReadAll(resp.Body)
		resp.Body.Close()
		if err != nil || string(body) != tc.body || resp.StatusCode != tc.status {
			t.Fatal("unexpected stream response")
		}
	}
	if err := c.Delete(ctx, ref); err != nil {
		t.Fatal(err)
	}
	if _, err := c.Open(ctx, "s3://fixture/chatnet/chat/12/missing", ""); !errors.Is(err, ErrObjectNotFound) {
		t.Fatalf("404 was not mapped to ErrObjectNotFound: %v", err)
	}
	rejected := "s3://fixture/chatnet/chat/12/rejected"
	if err := c.Put(ctx, rejected, "text/plain", 3, strings.NewReader("abc")); err == nil {
		t.Error("accepted rejected upload")
	}
	if _, err := c.Inspect(ctx, rejected); err == nil {
		t.Error("accepted rejected inspect")
	}
	if _, err := c.Open(ctx, rejected, ""); err == nil {
		t.Error("accepted rejected stream")
	}
	if err := c.Delete(ctx, rejected); err == nil {
		t.Error("accepted rejected delete")
	}
	if err := c.Put(ctx, ref, "text/plain", 0, strings.NewReader("")); err == nil {
		t.Error("accepted zero-size upload")
	}
}

func TestListChatObjectsFiltersScopeAndPreservesCursor(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		q := r.URL.Query()
		if r.Method != http.MethodGet || q.Get("prefix") != "chatnet/chat/" || q.Get("max-keys") != "300" || q.Get("continuation-token") != "page + / =" {
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		_, _ = io.WriteString(w, `<ListBucketResult><Contents><Key>chatnet/chat/12/a.jpg</Key><LastModified>2026-12-01T00:00:00Z</LastModified></Contents><Contents><Key>chatnet/feed/12/b.jpg</Key><LastModified>2026-12-01T00:00:00Z</LastModified></Contents><Contents><Key>chatnet/chat/12/no-date.jpg</Key></Contents><NextContinuationToken>next-page</NextContinuationToken></ListBucketResult>`)
	}))
	t.Cleanup(server.Close)
	c := fixtureClient(t, server.URL, server.Client())
	objects, next, err := c.ListChatObjects(context.Background(), "page + / =")
	if err != nil || len(objects) != 1 || objects[0].StorageRef != "s3://fixture/chatnet/chat/12/a.jpg" || next != "next-page" {
		t.Fatalf("unexpected bounded chat listing: %v %q %v", objects, next, err)
	}
}

func TestObjectStoreConfigurationAndUnconfiguredCalls(t *testing.T) {
	for name, value := range map[string]string{
		"S3_ENDPOINT": " http://127.0.0.1:1/ ", "S3_BUCKET": " fixture ", "S3_REGION": " test-region ",
		"S3_ACCESS_KEY_ID": " fixture-access ", "S3_SECRET_ACCESS_KEY": " fixture-only ", "S3_FORCE_PATH_STYLE": "",
	} {
		t.Setenv(name, value)
	}
	for _, tc := range []struct {
		value     string
		pathStyle bool
	}{{"", true}, {"false", false}, {"true", true}, {"invalid", true}} {
		t.Setenv("S3_FORCE_PATH_STYLE", tc.value)
		c := NewFromEnv()
		if !c.Configured() || c.bucket != "fixture" || c.forcePathStyle != tc.pathStyle || c.endpoint.Host != "127.0.0.1:1" {
			t.Fatal("unexpected fixture configuration")
		}
	}
	t.Setenv("S3_ENDPOINT", "://invalid")
	c := NewFromEnv()
	if c.Configured() {
		t.Fatal("accepted malformed endpoint")
	}
	ctx := context.Background()
	ref := "s3://fixture/chatnet/chat/12/a.jpg"
	if _, err := c.PresignPut("chat", 12, "a.jpg", time.Minute); err == nil {
		t.Error("unconfigured presign succeeded")
	}
	if _, err := c.SignedGetURL(ref, time.Minute); err == nil {
		t.Error("unconfigured signed get succeeded")
	}
	if err := c.Put(ctx, ref, "text/plain", 1, strings.NewReader("a")); err == nil {
		t.Error("unconfigured upload succeeded")
	}
	if _, err := c.Inspect(ctx, ref); err == nil {
		t.Error("unconfigured inspect succeeded")
	}
	if _, err := c.Open(ctx, ref, ""); err == nil {
		t.Error("unconfigured open succeeded")
	}
	if err := c.Delete(ctx, ref); err == nil {
		t.Error("unconfigured delete succeeded")
	}
	if _, _, err := c.ListChatObjects(ctx, ""); err == nil {
		t.Error("unconfigured list succeeded")
	}
	if _, err := c.signedURL(http.MethodGet, "chatnet/chat/12/a.jpg", time.Now()); err == nil {
		t.Error("unconfigured signer succeeded")
	}
}

type fixtureTransport func(*http.Request) (*http.Response, error)

func (f fixtureTransport) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

func TestObjectStoreTransportFailures(t *testing.T) {
	failure := errors.New("fixture transport failure")
	client := &http.Client{Transport: fixtureTransport(func(*http.Request) (*http.Response, error) {
		return nil, failure
	})}
	c := fixtureClient(t, "http://127.0.0.1:1", client)
	ctx := context.Background()
	ref := "s3://fixture/chatnet/chat/12/a.jpg"
	for _, tc := range []struct {
		name string
		run  func() error
	}{
		{"put", func() error { return c.Put(ctx, ref, "text/plain", 1, strings.NewReader("a")) }},
		{"inspect", func() error { _, err := c.Inspect(ctx, ref); return err }},
		{"open", func() error { _, err := c.Open(ctx, ref, ""); return err }},
		{"delete", func() error { return c.Delete(ctx, ref) }},
		{"list", func() error { _, _, err := c.ListChatObjects(ctx, ""); return err }},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if err := tc.run(); !errors.Is(err, failure) {
				t.Fatalf("transport failure lost: %v", err)
			}
		})
	}
	for _, key := range []string{"", "chatnet/../a.jpg"} {
		if _, err := c.signedURL(http.MethodGet, key, time.Now()); err == nil {
			t.Error("signed invalid object key")
		}
	}
}

func TestListChatObjectsInvalidResponses(t *testing.T) {
	for _, tc := range []struct {
		name, body string
		status     int
		wantError  bool
	}{
		{"denied", "", http.StatusForbidden, true},
		{"malformed", "<broken", http.StatusOK, true},
		{"empty", "<ListBucketResult></ListBucketResult>", http.StatusOK, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				w.WriteHeader(tc.status)
				_, _ = io.WriteString(w, tc.body)
			}))
			defer server.Close()
			c := fixtureClient(t, server.URL, server.Client())
			items, next, err := c.ListChatObjects(context.Background(), "")
			if (err != nil) != tc.wantError || len(items) != 0 || next != "" {
				t.Fatalf("unexpected list result: %v %q %v", items, next, err)
			}
		})
	}
}

func FuzzStorageReferenceOwnership(f *testing.F) {
	for _, seed := range []string{"", "s3://fixture/chatnet/chat/12/a.jpg", "s3://fixture/chatnet/chat/123/a.jpg", "s3://fixture/chatnet/chat/12/../123/a.jpg", "s3://other/chatnet/chat/12/a.jpg", "s3://fixture/chatnet/feed/12/a.jpg", "s3://fixture/chatnet/chat/12/%2e%2e.jpg"} {
		f.Add(seed)
	}
	f.Fuzz(func(t *testing.T, ref string) {
		c := fixtureClient(t, "http://127.0.0.1:1", nil)
		if c.Owns(ref, "chat", 12) && (!strings.HasPrefix(ref, "s3://fixture/chatnet/chat/12/") || strings.Contains(ref, "..") || c.Owns(ref, "chat", 123) || c.Owns(ref, "feed", 12)) {
			t.Fatal("ownership crossed storage scope or user boundary")
		}
	})
}

func FuzzPresignedObjectKeyIsolation(f *testing.F) {
	for _, seed := range []string{"a.jpg", "", "../private.jpg", "%2e%2e.jpg", "a b.jpg", "a?x=y#z", "đường dẫn/写真.jpg", "a\x00b", "a\xffb", "//nested///file", "\\other\\file"} {
		f.Add(seed)
	}
	f.Fuzz(func(t *testing.T, suffix string) {
		c := fixtureClient(t, "http://127.0.0.1:1/storage", nil)
		ref := "s3://fixture/chatnet/chat/12/" + suffix
		signed, err := c.SignedGetURL(ref, time.Minute)
		if !c.Owns(ref, "chat", 12) {
			if err == nil {
				t.Fatal("signed rejected storage reference")
			}
			return
		}
		if err != nil {
			t.Fatal(err)
		}
		u, err := url.Parse(signed)
		if err != nil || u.Host != "127.0.0.1:1" || u.Fragment != "" || (u.Path != "/storage/fixture/chatnet/chat/12" && !strings.HasPrefix(u.Path, "/storage/fixture/chatnet/chat/12/")) || len(u.Query()) != 6 || len(u.Query().Get("X-Amz-Signature")) != 64 {
			t.Fatal("signed URL escaped the intended origin, scope, or signature query")
		}
	})
}
