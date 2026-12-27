package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/objectstore"
	"context"
	"encoding/json"
	"fmt"
	"github.com/google/uuid"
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

func TestProfileAssetCleanupLockIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	cfg.ConnConfig.RuntimeParams["application_name"] = "profile-asset-lock-" + uuid.NewString()
	app := cfg.ConnConfig.RuntimeParams["application_name"]
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	const secret = "profile-asset-lock-fixture"
	for _, first := range []string{"DELETE", "HEAD"} {
		t.Run(first, func(t *testing.T) {
			var id int64
			name := fmt.Sprintf("asset_%d", time.Now().UnixNano())
			if e := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&id); e != nil {
				t.Fatal(e)
			}
			defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id)
			defer db.Exec(context.Background(), "DELETE FROM conversations WHERE created_by=$1", id)
			var tokens [2]string
			for i := range tokens {
				sid := uuid.NewString()
				if _, e := db.Exec(ctx, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", sid+"-fixture", id, sid); e != nil {
					t.Fatal(e)
				}
				token, e := authx.Sign(secret, id, name, name, sid)
				if e != nil {
					t.Fatal(e)
				}
				tokens[i] = token
			}
			ref := func(file string) string { return fmt.Sprintf("s3://fixture/chatnet/profile/%d/%s", id, file) }
			path := func(file string) string { return fmt.Sprintf("/fixture/chatnet/profile/%d/%s", id, file) }
			old, newRef := ref("old.png"), ref("contested.png")
			if _, e := db.Exec(ctx, "UPDATE users SET avatar_ref=$1 WHERE id=$2", old, id); e != nil {
				t.Fatal(e)
			}
			var mu sync.Mutex
			exists := true
			heads, deletes := 0, 0
			entered, release := make(chan struct{}), make(chan struct{})
			var enteredOnce, releaseOnce sync.Once
			unblock := func() { releaseOnce.Do(func() { close(release) }) }
			provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if r.URL.Path != path("contested.png") {
					t.Error("unexpected object access")
					w.WriteHeader(404)
					return
				}
				if r.Method == first {
					enteredOnce.Do(func() { close(entered) })
					select {
					case <-release:
					case <-r.Context().Done():
						return
					}
				}
				mu.Lock()
				defer mu.Unlock()
				switch r.Method {
				case "HEAD":
					heads++
					if !exists {
						w.WriteHeader(404)
						return
					}
					w.Header().Set("Content-Type", "image/png")
					w.Header().Set("Content-Length", "10")
					w.WriteHeader(200)
				case "DELETE":
					deletes++
					exists = false
					w.WriteHeader(204)
				default:
					t.Error("unexpected storage operation")
					w.WriteHeader(405)
				}
			}))
			defer provider.Close()
			var workers sync.WaitGroup
			defer func() { unblock(); workers.Wait() }()
			for k, v := range map[string]string{"S3_ENDPOINT": provider.URL, "S3_BUCKET": "fixture", "S3_REGION": "us-east-1", "S3_ACCESS_KEY_ID": "fixture", "S3_SECRET_ACCESS_KEY": "fixture", "S3_FORCE_PATH_STYLE": "true"} {
				t.Setenv(k, v)
			}
			s := &server{db: db, jwtSecret: secret, storage: objectstore.NewFromEnv()}
			mux := http.NewServeMux()
			mux.Handle("POST /api/conversations/groups", authx.SessionMiddleware(secret, db, http.HandlerFunc(s.createGroup)))
			mux.Handle("PUT /api/profile/media", authx.SessionMiddleware(secret, db, http.HandlerFunc(s.updateProfileMedia)))
			attachment := fmt.Sprintf(`{"storageRef":%q,"name":"contested.png","sizeBytes":10,"contentType":"image/png","kind":"image"}`, newRef)
			start := func(actor int, method, endpoint, body string) <-chan int {
				result := make(chan int, 1)
				workers.Add(1)
				go func() {
					defer workers.Done()
					r := httptest.NewRequest(method, endpoint, strings.NewReader(body)).WithContext(ctx)
					r.Header.Set("Authorization", "Bearer "+tokens[actor])
					w := httptest.NewRecorder()
					mux.ServeHTTP(w, r)
					result <- w.Code
				}()
				return result
			}
			cleanup := func() <-chan int {
				return start(0, "POST", "/api/conversations/groups", `{"name":"","avatar":`+attachment+`}`)
			}
			attach := func() <-chan int {
				return start(1, "PUT", "/api/profile/media", `{"kind":"avatar","attachment":`+attachment+`}`)
			}
			var cleanDone, attachDone <-chan int
			if first == "DELETE" {
				cleanDone = cleanup()
			} else {
				attachDone = attach()
			}
			select {
			case <-entered:
			case <-time.After(3 * time.Second):
				t.Fatal("storage gate not reached", first)
			}
			var holder int
			if e := db.QueryRow(ctx, `SELECT a.pid FROM pg_stat_activity a WHERE a.application_name=$1 AND EXISTS(SELECT 1 FROM pg_locks l WHERE l.pid=a.pid AND l.locktype='advisory' AND l.granted)`, app).Scan(&holder); e != nil {
				t.Fatal("fixture lock holder", e)
			}
			if first == "DELETE" {
				attachDone = attach()
			} else {
				cleanDone = cleanup()
			}
			deadline := time.Now().Add(3 * time.Second)
			for {
				var waiting bool
				if e := db.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM pg_stat_activity a WHERE a.application_name=$1 AND $2::int=ANY(pg_blocking_pids(a.pid)) AND EXISTS(SELECT 1 FROM pg_locks l WHERE l.pid=a.pid AND l.locktype='advisory' AND NOT l.granted))`, app, holder).Scan(&waiting); e != nil {
					t.Fatal(e)
				}
				if waiting {
					break
				}
				if time.Now().After(deadline) {
					t.Fatal("second operation did not wait on exact advisory holder")
				}
				select {
				case <-ctx.Done():
					t.Fatal(ctx.Err())
				case <-time.After(5 * time.Millisecond):
				}
			}
			var during string
			if e := db.QueryRow(ctx, "SELECT avatar_ref FROM users WHERE id=$1", id).Scan(&during); e != nil || during != old {
				t.Fatal("uncommitted avatar became visible", e)
			}
			unblock()
			get := func(result <-chan int) int {
				t.Helper()
				select {
				case code := <-result:
					return code
				case <-ctx.Done():
					t.Fatal(ctx.Err())
					return 0
				}
			}
			if got := get(cleanDone); got != 400 {
				t.Fatal("invalid group request", got)
			}
			wantCode, wantRef, wantExists, wantDeletes := 200, newRef, true, 0
			if first == "DELETE" {
				wantCode, wantRef, wantExists, wantDeletes = 400, old, false, 1
			}
			if got := get(attachDone); got != wantCode {
				t.Fatal("profile attach status", got, wantCode)
			}
			workers.Wait()
			var actual string
			var groups int
			if e := db.QueryRow(ctx, "SELECT avatar_ref,(SELECT count(*) FROM conversations WHERE created_by=$1) FROM users WHERE id=$1", id).Scan(&actual, &groups); e != nil || actual != wantRef || groups != 0 {
				t.Fatal("incorrect durable avatar or group", e, groups)
			}
			mu.Lock()
			gotExists, gotHeads, gotDeletes := exists, heads, deletes
			mu.Unlock()
			if gotExists != wantExists || gotHeads != 1 || gotDeletes != wantDeletes {
				t.Fatalf("storage outcome exists=%v HEAD=%d DELETE=%d", gotExists, gotHeads, gotDeletes)
			}
		})
	}
}
