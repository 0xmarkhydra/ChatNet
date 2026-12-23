package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/objectstore"
	"context"
	"encoding/json"
	"fmt"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync"
	"testing"
	"time"
)

func TestGroupCreationAvatarIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	var ids [2]int64
	var names [2]string
	for i := range ids {
		names[i] = fmt.Sprintf("avatar_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE created_by=$1", ids[0])
	token, err := authx.Sign("group-avatar-fixture", ids[0], names[0], names[0])
	if err != nil {
		t.Fatal(err)
	}
	var mu sync.Mutex
	deleted := map[string]int{}
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		mu.Lock()
		defer mu.Unlock()
		if !strings.Contains(r.URL.Path, fmt.Sprintf("/profile/%d/", ids[0])) {
			t.Error("unexpected foreign object access")
			w.WriteHeader(404)
			return
		}
		switch r.Method {
		case "HEAD":
			if strings.HasSuffix(r.URL.Path, ".pdf") {
				w.Header().Set("Content-Type", "application/pdf")
			} else {
				w.Header().Set("Content-Type", "image/png")
			}
			w.Header().Set("Content-Length", "10")
			w.WriteHeader(200)
		case "DELETE":
			deleted[r.URL.Path]++
			w.WriteHeader(204)
		default:
			t.Error("unexpected storage method")
			w.WriteHeader(405)
		}
	}))
	defer provider.Close()
	for k, v := range map[string]string{"S3_ENDPOINT": provider.URL, "S3_BUCKET": "fixture", "S3_REGION": "us-east-1", "S3_ACCESS_KEY_ID": "fixture", "S3_SECRET_ACCESS_KEY": "fixture", "S3_FORCE_PATH_STYLE": "true"} {
		t.Setenv(k, v)
	}
	s := &server{db: db, redis: rdb, storage: objectstore.NewFromEnv()}
	h := authx.Middleware("group-avatar-fixture", http.HandlerFunc(s.createGroup))
	call := func(body string, code int) conversation {
		t.Helper()
		r := httptest.NewRequest("POST", "/api/conversations/groups", strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		if w.Code != code {
			t.Fatalf("status %d want %d: %s", w.Code, code, w.Body.String())
		}
		var c conversation
		if code == 201 {
			if err := json.Unmarshal(w.Body.Bytes(), &c); err != nil {
				t.Fatal(err)
			}
		}
		return c
	}
	ref := func(owner int64, name string) string {
		return fmt.Sprintf("s3://fixture/chatnet/profile/%d/%s", owner, name)
	}
	body := func(name string, owner int64, file, extra string) string {
		return fmt.Sprintf(`{"name":%q,"avatar":{"storageRef":%q,"name":%q,"sizeBytes":10,"contentType":"image/png","kind":"image"}%s}`, name, ref(owner, file), file, extra)
	}
	assertRef := func(id int64, want string) {
		t.Helper()
		var got string
		if e := db.QueryRow(ctx, "SELECT COALESCE(group_avatar_ref,'') FROM conversations WHERE id=$1", id).Scan(&got); e != nil || got != want {
			t.Fatalf("avatar ref %q want %q: %v", got, want, e)
		}
	}
	old := call(`{"name":"old"}`, 201)
	assertRef(old.ID, "")
	created := call(body("new", ids[0], "group.png", ""), 201)
	assertRef(created.ID, ref(ids[0], "group.png"))
	if created.AvatarURL == "" {
		t.Fatal("missing avatar URL")
	}
	call(body("foreign", ids[1], "foreign.png", ""), 400)
	call(body("nonimage", ids[0], "bad.pdf", ""), 400)
	call(body("nonfriend", ids[0], "unused.png", fmt.Sprintf(`,"usernames":[%q]`, names[1])), 403)
	call(body("", ids[0], "invalid.png", ""), 400)
	call(body("", ids[0], "group.png", ""), 400)
	if _, err = db.Exec(ctx, "UPDATE users SET avatar_ref=$2 WHERE id=$1", ids[0], ref(ids[0], "profile.png")); err != nil {
		t.Fatal(err)
	}
	call(body("", ids[0], "profile.png", ""), 400)
	// Previously accepted aliases can resolve to the same S3 object.
	if _, err = db.Exec(ctx, "UPDATE users SET avatar_ref=$2 WHERE id=$1", ids[0], ref(ids[0], "/historical.png")); err != nil {
		t.Fatal(err)
	}
	call(body("", ids[0], "historical.png", ""), 400)
	call(body("alias", ids[0], "/group.png", ""), 400)
	mu.Lock()
	defer mu.Unlock()
	wanted := map[string]bool{"bad.pdf": true, "unused.png": true, "invalid.png": true}
	if len(deleted) != len(wanted) {
		t.Fatalf("unexpected deletes: %v", deleted)
	}
	for path, n := range deleted {
		parts := strings.Split(path, "/")
		if !wanted[parts[len(parts)-1]] || n != 1 {
			t.Fatalf("wrong delete: %s %d", path, n)
		}
	}
	var count int
	if err = db.QueryRow(ctx, "SELECT COUNT(*) FROM conversations WHERE created_by=$1", ids[0]).Scan(&count); err != nil || count != 2 {
		t.Fatalf("group count %d: %v", count, err)
	}
}
