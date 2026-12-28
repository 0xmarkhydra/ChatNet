package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/onesignalx"
	"context"
	"fmt"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"golang.org/x/crypto/bcrypt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"
)

func TestChatLockPINHashAndVerify(t *testing.T) {
	pepper := []byte("test-pepper-secret")
	hash, err := hashChatLockPIN(pepper, 42, "123456")
	if err != nil {
		t.Fatalf("hash failed: %v", err)
	}
	if !verifyChatLockPIN(pepper, 42, "123456", hash) {
		t.Fatal("expected valid PIN to verify")
	}
	if verifyChatLockPIN(pepper, 42, "654321", hash) {
		t.Fatal("expected wrong PIN to fail")
	}
	if verifyChatLockPIN(pepper, 99, "123456", hash) {
		t.Fatal("expected PIN bound to another user to fail")
	}
	if verifyChatLockPIN([]byte("other-pepper"), 42, "123456", hash) {
		t.Fatal("expected wrong pepper to fail")
	}
}

func TestChatLockBackoffDuration(t *testing.T) {
	cases := []struct {
		attempts int
		want     time.Duration
	}{
		{0, 0},
		{4, 0},
		{5, time.Minute},
		{6, 2 * time.Minute},
		{7, 4 * time.Minute},
		{20, 24 * time.Hour},
	}
	for _, tc := range cases {
		if got := chatLockBackoffDuration(tc.attempts); got != tc.want {
			t.Errorf("attempts=%d: got %v, want %v", tc.attempts, got, tc.want)
		}
	}
}

func TestValidChatLockPIN(t *testing.T) {
	for _, pin := range []string{"000000", "123456", "987654"} {
		if !validChatLockPIN.MatchString(pin) {
			t.Errorf("expected %q to be valid", pin)
		}
	}
	for _, pin := range []string{"", "1234", "12345", "1234567", "12345a"} {
		if validChatLockPIN.MatchString(pin) {
			t.Errorf("expected %q to be invalid", pin)
		}
	}
}

func TestChatLockAttemptIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("requires isolated PostgreSQL and Redis")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err := rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	t.Setenv("CHAT_LOCK_PEPPER", "fixture-chatlock-only")
	s := &server{db: db, redis: rdb, jwtSecret: "fixture-test"}
	mux := http.NewServeMux()
	mux.Handle("PUT /api/chat-lock/pin", authx.Middleware(s.jwtSecret, http.HandlerFunc(s.setChatLockPIN)))
	mux.Handle("DELETE /api/chat-lock/pin", authx.Middleware(s.jwtSecret, http.HandlerFunc(s.deleteChatLockPIN)))
	mux.Handle("POST /api/chat-lock/unlock", authx.Middleware(s.jwtSecret, http.HandlerFunc(s.unlockChatLock)))
	// Retain rate counters throughout each scenario, then remove only keys
	// belonging to newly created fixture accounts.
	rateBuckets := make(map[int64]int64)
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		var keys []string
		for id, start := range rateBuckets {
			for bucket := start; bucket <= time.Now().Unix()/600; bucket++ {
				keys = append(keys, fmt.Sprintf("chatnet:rate:chat-lock-password:%d:%d", bucket, id))
			}
		}
		if len(keys) == 0 {
			return
		}
		if err := rdb.Del(cleanup, keys...).Err(); err != nil {
			t.Error(err)
			return
		}
		if n, err := rdb.Exists(cleanup, keys...).Result(); err != nil || n != 0 {
			t.Error("fixture chat lock rate keys remain", err)
		}
	}()
	newUser := func() (int64, string) {
		t.Helper()
		name := fmt.Sprintf("pin_fixture_%d", time.Now().UnixNano())
		hash, err := bcrypt.GenerateFromPassword([]byte("synthetic-pass"), bcrypt.MinCost)
		if err != nil {
			t.Fatal(err)
		}
		var id int64
		if err = db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,$3,$2) RETURNING id`, name+"@example.invalid", name, string(hash)).Scan(&id); err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id) })
		bucket := time.Now().Unix() / 600
		key := fmt.Sprintf("chatnet:rate:chat-lock-password:%d:%d", bucket, id)
		if n, err := rdb.Exists(ctx, key).Result(); err != nil || n != 0 {
			t.Fatal("chat lock fixture rate key occupied", err)
		}
		rateBuckets[id] = bucket
		token, err := authx.Sign(s.jwtSecret, id, name, name)
		if err != nil {
			t.Fatal(err)
		}
		return id, token
	}
	pinPath, unlockPath := "/api/chat-lock/pin", "/api/chat-lock/unlock"
	call := func(token, method, path, body string) int {
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w.Code
	}
	expect := func(token, method, path, body string, want int) {
		t.Helper()
		if got := call(token, method, path, body); got != want {
			t.Fatalf("%s %s status %d want %d", method, path, got, want)
		}
	}
	checkCounter := func(id int64, want int, locked bool) {
		t.Helper()
		var count int
		var isLocked bool
		if err := db.QueryRow(ctx, "SELECT failed_attempts,locked_until IS NOT NULL FROM user_chat_locks WHERE user_id=$1", id).Scan(&count, &isLocked); err != nil || count != want || isLocked != locked {
			t.Fatalf("counter=%d locked=%v err=%v", count, isLocked, err)
		}
	}
	id, token := newUser()
	expect(token, "PUT", pinPath, `{"pin":"123456","password":"synthetic-pass"}`, 200)
	for i := 0; i < 5; i++ {
		want := 403
		if i == 4 {
			want = 429
		}
		expect(token, "PUT", pinPath, `{"pin":"234567","currentPin":"999999"}`, want)
	}
	checkCounter(id, 5, true)
	expect(token, "POST", unlockPath, `{"pin":"123456"}`, 429)
	expect(token, "PUT", pinPath, `{"pin":"234567","password":"synthetic-pass"}`, 200)
	expect(token, "POST", unlockPath, `{"pin":"234567"}`, 200)
	checkCounter(id, 0, false)
	start := make(chan struct{})
	result := make(chan int, 20)
	for i := 0; i < 20; i++ {
		go func(i int) {
			<-start
			if i%2 == 0 {
				result <- call(token, "POST", unlockPath, `{"pin":"999999"}`)
			} else {
				result <- call(token, "PUT", pinPath, `{"pin":"345678","currentPin":"999999"}`)
			}
		}(i)
	}
	close(start)
	forbidden, limited := 0, 0
	for range 20 {
		switch status := <-result; status {
		case 403:
			forbidden++
		case 429:
			limited++
		default:
			t.Fatalf("concurrent status %d", status)
		}
	}
	if forbidden != 4 || limited != 16 {
		t.Fatalf("forbidden=%d limited=%d", forbidden, limited)
	}
	checkCounter(id, 5, true)
	// Account password limiter is shared across setup/recovery and deletion.
	_, other := newUser()
	for i := 0; i < 5; i++ {
		if i%2 == 0 {
			expect(other, "PUT", pinPath, `{"pin":"123456","password":"wrong"}`, 403)
		} else {
			expect(other, "DELETE", pinPath, `{"password":"wrong"}`, 403)
		}
	}
	expect(other, "PUT", pinPath, `{"pin":"123456","password":"synthetic-pass"}`, 429)
	expect(other, "DELETE", pinPath, `{"password":"synthetic-pass"}`, 429)

	t.Run("delete PIN during concurrent sends", func(t *testing.T) {
		t.Setenv("CHATNET_E2EE_EXPERIMENTAL", "0")
		peer, _ := newUser()
		s.push = onesignalx.New("", "")
		mux.Handle("POST /api/conversations/{id}/messages", authx.Middleware(s.jwtSecret, http.HandlerFunc(s.createMessage)))
		const rounds, sends = 16, 4
		for round := 0; round < rounds; round++ {
			// Use a fresh synthetic account for each round; do not bypass
			// the shared five-attempt password limiter.
			owner, _ := newUser()
			var room int64
			if err := db.QueryRow(ctx, `INSERT INTO conversations(type,direct_key,created_by)
				VALUES('direct',$1,$2) RETURNING id`, directKey(owner, peer), owner).Scan(&room); err != nil {
				t.Fatal(err)
			}
			t.Cleanup(func() { db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room) })
			if _, err := db.Exec(ctx, `INSERT INTO conversation_members(conversation_id,user_id,role)
				VALUES($1,$2,'member'),($1,$3,'member')`, room, owner, peer); err != nil {
				t.Fatal(err)
			}
			sessionID := fmt.Sprintf("pin-race-%d", owner)
			ownerToken, err := authx.Sign(s.jwtSecret, owner, "pin-fixture", "PIN fixture", sessionID)
			if err != nil {
				t.Fatal(err)
			}
			defer rdb.Del(context.Background(), chatLockSessionKey(owner, sessionID))
			path := fmt.Sprintf("/api/conversations/%d/messages", room)
			expect(ownerToken, "PUT", pinPath, `{"pin":"123456","password":"synthetic-pass"}`, 200)
			if _, err := db.Exec(ctx, "UPDATE conversation_members SET locked_at=NOW() WHERE conversation_id=$1 AND user_id=$2", room, owner); err != nil {
				t.Fatal(err)
			}
			expect(ownerToken, "POST", unlockPath, `{"pin":"123456"}`, 200)
			start := make(chan struct{})
			type result struct {
				operation string
				status    int
			}
			results := make(chan result, sends+1)
			go func() {
				<-start
				results <- result{"delete", call(ownerToken, "DELETE", pinPath, `{"password":"synthetic-pass"}`)}
			}()
			for i := 0; i < sends; i++ {
				go func(i int) {
					<-start
					body := fmt.Sprintf(`{"text":"concurrent fixture","clientId":"pin-race-%d-%d"}`, round, i)
					results <- result{"send", call(ownerToken, "POST", path, body)}
				}(i)
			}
			close(start)
			for i := 0; i <= sends; i++ {
				got := <-results
				want := 201
				if got.operation == "delete" {
					want = 200
				}
				if got.status != want {
					t.Errorf("round %d %s: status %d want %d", round, got.operation, got.status, want)
				}
			}
			var pinExists, locked bool
			if err := db.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM user_chat_locks WHERE user_id=$1),
				EXISTS(SELECT 1 FROM conversation_members WHERE user_id=$1 AND locked_at IS NOT NULL)`, owner).Scan(&pinExists, &locked); err != nil || pinExists || locked {
				t.Fatalf("round %d PIN remains=%v locked=%v err=%v", round, pinExists, locked, err)
			}
			var count int
			if err := db.QueryRow(ctx, "SELECT count(*) FROM messages WHERE conversation_id=$1 AND user_id=$2", room, owner).Scan(&count); err != nil || count != sends {
				t.Fatalf("round %d message count %d want %d: %v", round, count, sends, err)
			}
		}
	})
}
