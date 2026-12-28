package main

import (
	"bytes"
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/objectstore"
	"context"
	"encoding/json"
	"fmt"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"image"
	"image/color"
	"image/png"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"strings"
	"sync"
	"sync/atomic"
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
	firstBucket := time.Now().Unix() / 3600
	keys := func(end int64) []string {
		var owned []string
		for bucket := firstBucket; bucket <= end; bucket++ {
			owned = append(owned, fmt.Sprintf("chatnet:rate:community:create:%d:%d", bucket, ids[0]))
		}
		return owned
	}
	if n, err := rdb.Exists(ctx, keys(firstBucket)...).Result(); err != nil || n != 0 {
		t.Fatal("group avatar fixture keys occupied", err)
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		owned := keys(time.Now().Unix() / 3600)
		if err := rdb.Del(cleanup, owned...).Err(); err != nil {
			t.Error("group avatar fixture cleanup", err)
			return
		}
		if n, err := rdb.Exists(cleanup, owned...).Result(); err != nil || n != 0 {
			t.Error("group avatar fixture keys remain", err)
		}
	}()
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

func TestGroupChannelAvatarCommitRecoveryIntegration(t *testing.T) {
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
	const secret = "group-channel-avatar-recovery-fixture"
	var ids [4]int64
	var tokens [5]string
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, sql, args...); e != nil {
			t.Fatal(e)
		}
	}
	session := func(id int64, name string) string {
		t.Helper()
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", sid+"-fixture", id, sid)
		token, e := authx.Sign(secret, id, name, name, sid)
		if e != nil {
			t.Fatal(e)
		}
		return token
	}
	for i := range ids {
		name := fmt.Sprintf("groupasset_%d_%d", time.Now().UnixNano(), i)
		if e := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i] = session(ids[i], name)
		if i == 0 {
			tokens[4] = session(ids[i], name)
		}
	}
	ref := func(file string) string { return fmt.Sprintf("s3://fixture/chatnet/profile/%d/%s", ids[0], file) }
	path := func(file string) string { return fmt.Sprintf("/fixture/chatnet/profile/%d/%s", ids[0], file) }
	objects := map[string][]byte{}
	for i, file := range []string{"group-old.png", "group-new.png", "channel-old.png", "channel-new.png"} {
		img := image.NewRGBA(image.Rect(0, 0, 2, 2))
		img.Set(0, 0, color.RGBA{R: uint8(i + 1), B: 72, A: 255})
		var out bytes.Buffer
		if e := png.Encode(&out, img); e != nil {
			t.Fatal(e)
		}
		objects[path(file)] = out.Bytes()
	}
	var heads, deletes atomic.Int64
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		data, ok := objects[r.URL.Path]
		if !ok {
			w.WriteHeader(404)
			return
		}
		switch r.Method {
		case "HEAD":
			heads.Add(1)
			w.Header().Set("Content-Type", "image/png")
			w.Header().Set("Content-Length", fmt.Sprint(len(data)))
			w.WriteHeader(200)
		case "GET":
			w.Header().Set("Content-Type", "image/png")
			w.Header().Set("Content-Length", fmt.Sprint(len(data)))
			_, _ = w.Write(data)
		case "DELETE":
			deletes.Add(1)
			w.WriteHeader(204)
		default:
			t.Error("unexpected storage request")
			w.WriteHeader(405)
		}
	}))
	defer provider.Close()
	for k, v := range map[string]string{"S3_ENDPOINT": provider.URL, "S3_BUCKET": "fixture", "S3_REGION": "us-east-1", "S3_ACCESS_KEY_ID": "fixture", "S3_SECRET_ACCESS_KEY": "fixture", "S3_FORCE_PATH_STYLE": "true"} {
		t.Setenv(k, v)
	}
	s := &server{db: db, redis: rdb, jwtSecret: secret, storage: objectstore.NewFromEnv()}
	var room, channel int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by,group_avatar_ref) VALUES('group','fixture',$1,$2) RETURNING id", ids[0], ref("group-old.png")).Scan(&room); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	for i, role := range []string{"owner", "member", "admin"} {
		exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,$3)", room, ids[i], role)
	}
	if err = db.QueryRow(ctx, "INSERT INTO group_channels(conversation_id,name,created_by,private,avatar_ref) VALUES($1,'private fixture',$2,true,$3) RETURNING id", room, ids[0], ref("channel-old.png")).Scan(&channel); err != nil {
		t.Fatal(err)
	}
	exec("INSERT INTO group_channel_members(conversation_id,channel_id,user_id) VALUES($1,$2,$3),($1,$2,$4)", room, channel, ids[0], ids[1])
	mux := http.NewServeMux()
	for pattern, h := range map[string]http.HandlerFunc{
		"PUT /api/conversations/{id}/avatar":                                   s.updateGroupAvatar,
		"PUT /api/conversations/{id}/channels/{channelId}/avatar":              s.updateChannelAvatar,
		"GET /api/conversations/{id}/channels":                                 s.listGroupChannels,
		"DELETE /api/conversations/{id}/channels/{channelId}/members/{userId}": s.changePrivateChannelMember,
	} {
		mux.Handle(pattern, authx.SessionMiddleware(secret, db, h))
	}
	mux.HandleFunc("GET /api/media/chat/{id}", s.serveChatMedia)
	base := fmt.Sprintf("/api/conversations/%d", room)
	ch := fmt.Sprintf("%s/channels/%d", base, channel)
	req := func(actor int, method, endpoint, body string, want int) *httptest.ResponseRecorder {
		t.Helper()
		r := httptest.NewRequest(method, endpoint, strings.NewReader(body)).WithContext(ctx)
		if actor >= 0 {
			r.Header.Set("Authorization", "Bearer "+tokens[actor])
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("actor %d %s %s got %d want %d", actor, method, endpoint, w.Code, want)
		}
		return w
	}
	body := func(file string) string {
		if file == "" {
			return `{"attachment":null}`
		}
		return fmt.Sprintf(`{"attachment":{"storageRef":%q,"name":%q,"sizeBytes":%d,"contentType":"image/png","kind":"image"}}`, ref(file), file, len(objects[path(file)]))
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if e := db.QueryRow(ctx, `SELECT jsonb_build_object('room',(SELECT to_jsonb(c) FROM conversations c WHERE id=$1),
    'channels',(SELECT COALESCE(jsonb_agg(to_jsonb(gc) ORDER BY id),'[]') FROM group_channels gc WHERE conversation_id=$1),
    'members',(SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY channel_id,user_id),'[]') FROM group_channel_members m WHERE conversation_id=$1),
    'audit',(SELECT COALESCE(jsonb_agg(to_jsonb(a) ORDER BY id),'[]') FROM group_admin_audit a WHERE conversation_id=$1))::text`, room).Scan(&state); e != nil {
			t.Fatal(e)
		}
		return state
	}
	ticket := func(actor int, wantVisible bool) string {
		t.Helper()
		var list []groupChannel
		if e := json.Unmarshal(req(actor, "GET", base+"/channels", "", 200).Body.Bytes(), &list); e != nil {
			t.Fatal(e)
		}
		for _, c := range list {
			if c.ID == channel {
				if !wantVisible {
					t.Fatal("private channel exposed")
				}
				return c.AvatarURL
			}
		}
		if wantVisible {
			t.Fatal("private channel missing")
		}
		return ""
	}
	privateImage := func(raw, file string, want int) {
		t.Helper()
		u, e := url.Parse(raw)
		if e != nil || u.Path != fmt.Sprintf("/api/media/chat/%d", channel) || u.Query().Get("kind") != "channel-avatar" {
			t.Fatal("invalid private avatar ticket", e)
		}
		w := req(-1, "GET", u.RequestURI(), "", want)
		if want == 200 && !bytes.Equal(w.Body.Bytes(), objects[path(file)]) {
			t.Fatal("private image bytes differ")
		}
	}
	groupImage := func(raw, file string) {
		t.Helper()
		u, e := url.Parse(raw)
		local, _ := url.Parse(provider.URL)
		if e != nil || u.Host != local.Host || u.Scheme != local.Scheme || u.Path != path(file) {
			t.Fatal("group image does not target exact local object")
		}
		response, e := provider.Client().Get(u.String())
		if e != nil {
			t.Fatal(e)
		}
		defer response.Body.Close()
		data, e := io.ReadAll(io.LimitReader(response.Body, 1024))
		if e != nil || response.StatusCode != 200 || !bytes.Equal(data, objects[path(file)]) {
			t.Fatal("group image bytes differ", e)
		}
	}
	privateImage(ticket(1, true), "channel-old.png", 200)
	ticket(2, false)
	privateImage(s.channelAvatarTicket(ctx, channel, ids[2]), "", 404)
	prior := snapshot()
	beforeHeads := heads.Load()
	req(2, "PUT", ch+"/avatar", body("channel-new.png"), 404)
	req(1, "PUT", ch+"/avatar", body("channel-new.png"), 403)
	req(3, "PUT", base+"/avatar", body("group-new.png"), 403)
	if snapshot() != prior || heads.Load() != beforeHeads {
		t.Fatal("denied image update changed DB or accessed storage")
	}
	channels := []string{userChannel(ids[0]), userChannel(ids[1]), userChannel(ids[2]), userChannel(ids[3])}
	sub := rdb.Subscribe(ctx, channels...)
	defer sub.Close()
	for range channels {
		if _, e := sub.Receive(ctx); e != nil {
			t.Fatal(e)
		}
	}
	events := func(recipients int) {
		t.Helper()
		seen := map[string]bool{}
		marker := "group-channel-avatar-fixture-" + uuid.NewString()
		wait, stop := context.WithTimeout(ctx, 3*time.Second)
		defer stop()
		if n, e := rdb.Publish(wait, channels[0], marker).Result(); e != nil || n != 1 {
			t.Fatal("fixture marker", n, e)
		}
		for {
			m, e := sub.ReceiveMessage(wait)
			if e != nil {
				t.Fatal(e)
			}
			if m.Channel == channels[0] && m.Payload == marker {
				break
			}
			var event realtimeEvent
			allowed := false
			for _, ch := range channels[:recipients] {
				if m.Channel == ch {
					allowed = true
				}
			}
			if !allowed || seen[m.Channel] || json.Unmarshal([]byte(m.Payload), &event) != nil || event != (realtimeEvent{Type: "conversation.updated", ConversationID: room}) {
				t.Fatal("unexpected group/channel avatar invalidation", m.Channel)
			}
			seen[m.Channel] = true
		}
		if len(seen) != recipients {
			t.Fatal("missing avatar invalidation", len(seen), recipients)
		}
	}
	fault := func(endpoint, file, table, action string) {
		t.Helper()
		before := snapshot()
		ident := fmt.Sprintf("group_avatar_commit_%d", room)
		exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture avatar commit failure'; END $$")
		defer exec("DROP FUNCTION " + ident + "()")
		operation, predicate := "UPDATE", fmt.Sprintf("NEW.id=%d", room)
		if table == "group_channels" {
			predicate = fmt.Sprintf("NEW.id=%d", channel)
		}
		if table == "group_admin_audit" {
			operation, predicate = "INSERT", fmt.Sprintf("NEW.conversation_id=%d AND NEW.action='%s'", room, action)
		}
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", ident, operation, table, predicate, ident))
		defer exec("DROP TRIGGER " + ident + " ON " + table)
		req(0, "PUT", endpoint, body(file), 500)
		events(0)
		if snapshot() != before || deletes.Load() != 0 {
			t.Fatal("failed avatar update changed rows or deleted object")
		}
		privateImage(ticket(1, true), "channel-old.png", 200)
	}
	verify := func(endpoint, file, action string, recipients int) {
		t.Helper()
		var response struct {
			AvatarURL string `json:"avatarUrl"`
			AvatarSet bool   `json:"avatarSet"`
		}
		if e := json.Unmarshal(req(4, "PUT", endpoint, body(file), 200).Body.Bytes(), &response); e != nil || !response.AvatarSet {
			t.Fatal("avatar update response", e)
		}
		events(recipients)
		if endpoint == base+"/avatar" {
			groupImage(response.AvatarURL, file)
		} else {
			privateImage(response.AvatarURL, file, 200)
			privateImage(ticket(1, true), file, 200)
		}
		var n int
		if e := db.QueryRow(ctx, "SELECT count(*) FROM group_admin_audit WHERE conversation_id=$1 AND actor_id=$2 AND action=$3", room, ids[0], action).Scan(&n); e != nil || n != 1 {
			t.Fatal("expected one avatar audit", n, e)
		}
	}
	fault(base+"/avatar", "group-new.png", "conversations", "group.avatar.updated")
	fault(base+"/avatar", "group-new.png", "group_admin_audit", "group.avatar.updated")
	verify(base+"/avatar", "group-new.png", "group.avatar.updated", 3)
	fault(ch+"/avatar", "channel-new.png", "group_channels", "channel.avatar.updated")
	fault(ch+"/avatar", "channel-new.png", "group_admin_audit", "channel.avatar.updated")
	verify(ch+"/avatar", "channel-new.png", "channel.avatar.updated", 2)
	validTicket := ticket(1, true)
	privateImage(validTicket, "channel-new.png", 200)
	ticket(2, false)
	req(0, "DELETE", fmt.Sprintf("%s/members/%d", ch, ids[1]), "", 204)
	events(2)
	privateImage(validTicket, "", 404)
	ticket(1, false)
	// Group image and channel image remain independently stored.
	var groupRef, channelRef string
	if e := db.QueryRow(ctx, "SELECT c.group_avatar_ref,g.avatar_ref FROM conversations c JOIN group_channels g ON g.conversation_id=c.id WHERE c.id=$1 AND g.id=$2", room, channel).Scan(&groupRef, &channelRef); e != nil || groupRef != ref("group-new.png") || channelRef != ref("channel-new.png") {
		t.Fatal("independent refs changed", e)
	}
	req(4, "PUT", ch+"/avatar", body(""), 200)
	events(1)
	req(4, "PUT", base+"/avatar", body(""), 200)
	events(3)
	privateImage(s.channelAvatarTicket(ctx, channel, ids[0]), "", 404)
	final := snapshot()
	if e := database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	if snapshot() != final || deletes.Load() != 0 {
		t.Fatal("migration replay changed avatar refs/audit or deleted object")
	}
}
