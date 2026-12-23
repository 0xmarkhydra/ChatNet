package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestMutualFriendsReactionIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, e := pgxpool.New(ctx, dsn)
	if e != nil {
		t.Fatal(e)
	}
	defer db.Close()
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	const secret = "mutual-reaction-fixture"
	var ids [4]int64
	var token string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("mfr_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		if i == 0 {
			sid := uuid.NewString()
			exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", name+"-fixture", ids[i], sid)
			token, e = authx.Sign(secret, ids[i], name, name, sid)
			if e != nil {
				t.Fatal(e)
			}
		}
	}
	for _, i := range []int{0, 1} {
		exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')", ids[i], ids[2])
	}
	var post, comment int64
	if e = db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility) VALUES($1,'fixture','public') RETURNING id", ids[0]).Scan(&post); e != nil {
		t.Fatal(e)
	}
	if e = db.QueryRow(ctx, "INSERT INTO comments(post_id,user_id,content) VALUES($1,$2,'fixture') RETURNING id", post, ids[0]).Scan(&comment); e != nil {
		t.Fatal(e)
	}
	for _, i := range []int{0, 1, 3} {
		exec("INSERT INTO post_likes(post_id,user_id) VALUES($1,$2)", post, ids[i])
		exec("INSERT INTO comment_likes(comment_id,user_id) VALUES($1,$2)", comment, ids[i])
	}
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	mux.Handle("GET /api/posts/{id}/reactions", authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(s.listPostReactionUsers)))
	mux.Handle("GET /api/posts/{id}/comments/{commentId}/reactions", authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(s.listCommentReactionUsers)))
	check := func(want int64, blocked bool) {
		t.Helper()
		for _, p := range []string{fmt.Sprintf("/api/posts/%d/reactions", post), fmt.Sprintf("/api/posts/%d/comments/%d/reactions", post, comment)} {
			req := httptest.NewRequest("GET", p, nil).WithContext(ctx)
			req.Header.Set("Authorization", "Bearer "+token)
			w := httptest.NewRecorder()
			mux.ServeHTTP(w, req)
			var v struct{ Items []reactionUser }
			if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &v) != nil {
				t.Fatalf("%s: status %d body %s", p, w.Code, w.Body.String())
			}
			got := map[int64]*int64{}
			for _, item := range v.Items {
				got[item.UserID] = item.MutualFriendsCount
			}
			if n, ok := got[ids[0]]; !ok || n != nil {
				t.Fatalf("self count should be omitted: %s", w.Body.String())
			}
			if n := got[ids[3]]; n == nil || *n != 0 {
				t.Fatalf("zero count: %s", w.Body.String())
			}
			if n, ok := got[ids[1]]; blocked && ok || !blocked && (!ok || n == nil || *n != want) {
				t.Fatalf("candidate count: %s", w.Body.String())
			}
		}
	}
	check(1, false)
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[2], ids[0])
	check(0, false)
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[2], ids[0])
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[1], ids[2])
	check(0, false)
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[1], ids[2])
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[1], ids[0])
	check(0, true)
}
