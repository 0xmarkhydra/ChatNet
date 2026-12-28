package main

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/objectstore"
	"chatnet/internal/ratelimit"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestDataExportQueueIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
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

	// Account 0 owns an object that storage refuses; account 1 queues after it.
	var ids, exports [2]int64
	var tokens, sessions [2]string
	for i := range ids {
		name := fmt.Sprintf("export_queue_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		if _, err = db.Exec(ctx, "UPDATE users SET avatar_ref=$2 WHERE id=$1", ids[i], fmt.Sprintf("s3://fixture/chatnet/profile/%d/a.bin", ids[i])); err != nil {
			t.Fatal(err)
		}
		var sid string
		if err = db.QueryRow(ctx, "INSERT INTO auth_sessions(token_hash,user_id,expires_at) VALUES($1,$2,NOW()+INTERVAL '1 hour') RETURNING session_id::text", name, ids[i]).Scan(&sid); err != nil {
			t.Fatal(err)
		}
		sessions[i] = sid
		if tokens[i], err = authx.Sign("export-queue-test", ids[i], name, name, sid); err != nil {
			t.Fatal(err)
		}
		if err = db.QueryRow(ctx, "INSERT INTO account_data_exports(user_id) VALUES($1) RETURNING id", ids[i]).Scan(&exports[i]); err != nil {
			t.Fatal(err)
		}
	}
	firstBucket := time.Now().Unix() / 600
	keys := func(end int64) []string {
		var owned []string
		for i, uid := range ids {
			owned = append(owned, fmt.Sprintf("chatnet:auth:session:active:%d:%s", uid, sessions[i]))
			for bucket := firstBucket; bucket <= end; bucket++ {
				owned = append(owned, fmt.Sprintf("chatnet:rate:data-export-status:%d:%d", bucket, uid))
			}
		}
		return owned
	}
	if n, err := rdb.Exists(ctx, keys(firstBucket)...).Result(); err != nil || n != 0 {
		t.Fatal("export queue fixture keys occupied", err)
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		owned := keys(time.Now().Unix() / 600)
		if err := rdb.Del(cleanup, owned...).Err(); err != nil {
			t.Error("export queue fixture cleanup", err)
			return
		}
		if n, err := rdb.Exists(cleanup, owned...).Result(); err != nil || n != 0 {
			t.Error("export queue fixture keys remain", err)
		}
	}()
	var hang atomic.Bool
	reading, release := make(chan struct{}, 1), make(chan struct{})
	hung, canceled := make(chan struct{}, 1), make(chan struct{}, 1)
	object := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if strings.Contains(r.URL.Path, fmt.Sprintf("/profile/%d/", ids[0])) {
			if hang.Load() {
				hung <- struct{}{}
				<-r.Context().Done()
				canceled <- struct{}{}
				return
			}
			w.WriteHeader(403)
			return
		}
		reading <- struct{}{}
		select {
		case <-release:
			w.Write([]byte("fixture"))
		case <-r.Context().Done():
		}
	}))
	defer object.Close()
	for key, val := range map[string]string{"S3_ENDPOINT": object.URL, "S3_BUCKET": "fixture", "S3_REGION": "us-east-1", "S3_ACCESS_KEY_ID": "fixture", "S3_SECRET_ACCESS_KEY": "fixture", "S3_FORCE_PATH_STYLE": "true"} {
		t.Setenv(key, val)
	}
	store := objectstore.NewFromEnv()
	s := &server{db: db, redis: rdb, limiter: ratelimit.Limiter{Redis: rdb}, jwtSecret: "export-queue-test"}
	mux := http.NewServeMux()
	s.registerDataExports(mux)
	status := func(i int, code int, want string) {
		t.Helper()
		limited, stop := context.WithTimeout(ctx, 5*time.Second)
		defer stop()
		r := httptest.NewRequest("GET", fmt.Sprintf("/api/auth/data-exports/%d", exports[i]), nil).WithContext(limited)
		r.Header.Set("Authorization", "Bearer "+tokens[i])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != code || !strings.Contains(w.Body.String(), want) {
			t.Fatalf("status %d: %d %s, want %d %s", i, w.Code, w.Body.String(), code, want)
		}
	}

	if worked, e := s.processOneDataExport(ctx, store); e == nil || worked {
		t.Fatal("expected storage failure", worked, e)
	}
	status(0, 200, `"queued"`)

	// The next run skips the failed export. While it streams media, the status
	// call answers at once and another worker finds nothing to claim.
	done := make(chan error, 1)
	go func() {
		worked, e := s.processOneDataExport(ctx, store)
		if e == nil && !worked {
			e = fmt.Errorf("queue blocked by the failed export")
		}
		done <- e
	}()
	select {
	case <-reading:
	case e := <-done:
		t.Fatal(e)
	}
	status(1, 200, `"queued"`)
	if worked, e := s.processOneDataExport(ctx, store); e != nil || worked {
		t.Error("claimed an export that is already running or backing off", worked, e)
	}
	close(release)
	if e := <-done; e != nil {
		t.Fatal(e)
	}
	status(1, 200, `"ready"`)

	// Exercise both explicit cancellation and a real deadline after storage
	// starts reading. A canceled attempt must back off just like a timeout.
	hang.Store(true)
	waitFor := func(ch <-chan struct{}) {
		t.Helper()
		select {
		case <-ch:
		case <-ctx.Done():
			t.Fatal("storage barrier timeout", ctx.Err())
		}
	}
	for attempt := 2; attempt <= dataExportAttempts; attempt++ {
		if _, err = db.Exec(ctx, "UPDATE account_data_exports SET available_at=NOW() WHERE id=$1", exports[0]); err != nil {
			t.Fatal(err)
		}
		var limited context.Context
		var stop context.CancelFunc
		want := context.DeadlineExceeded
		if attempt < dataExportAttempts {
			limited, stop = context.WithCancel(ctx)
			want = context.Canceled
		} else {
			limited, stop = context.WithTimeout(ctx, 3*time.Second)
		}
		defer stop()
		failed := make(chan error, 1)
		go func() {
			worked, e := s.processOneDataExport(limited, store)
			if e == nil || worked {
				failed <- fmt.Errorf("unexpected success: worked=%t error=%v", worked, e)
				return
			}
			failed <- nil
		}()
		waitFor(hung)
		if want == context.Canceled {
			stop()
		}
		select {
		case e := <-failed:
			if e != nil {
				t.Fatal(e)
			}
		case <-ctx.Done():
			t.Fatal(ctx.Err())
		}
		if limited.Err() != want {
			t.Fatal("wrong context termination", limited.Err(), want)
		}
		waitFor(canceled)
		stop()
		var actual, chunks int
		var backedOff bool
		if err = db.QueryRow(ctx, `SELECT attempts,available_at>NOW(),(SELECT count(*) FROM account_data_export_chunks WHERE export_id=$1)
 FROM account_data_exports WHERE id=$1`, exports[0]).Scan(&actual, &backedOff, &chunks); err != nil || actual != attempt || backedOff != (attempt < dataExportAttempts) || chunks != 0 {
			t.Fatal("interrupted export corrupted retry state or published chunks", actual, backedOff, chunks, err)
		}
		if attempt < dataExportAttempts {
			status(0, 200, `"queued"`)
		}
		status(1, 200, `"ready"`)
	}
	status(0, 200, `"failed"`)
	if worked, e := s.processOneDataExport(ctx, store); e != nil || worked {
		t.Fatal("failed export claimed again", worked, e)
	}

	// Status polling is rate limited per account.
	for range 120 {
		if _, _, err = s.limiter.Allow(ctx, "data-export-status", fmt.Sprint(ids[1]), 120, 10*time.Minute); err != nil {
			t.Fatal(err)
		}
	}
	status(1, 429, "too many")
}
