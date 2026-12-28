package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestPlaceReviewsIntegration(t *testing.T) {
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
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	const secret = "place-review-fixture"
	var ids [3]int64
	var names, tokens, sessions [3]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		names[i] = fmt.Sprintf("pr_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		sessions[i] = sid
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", names[i]+"-fixture", ids[i], sid)
		tokens[i], e = authx.Sign(secret, ids[i], names[i], names[i], sid)
		if e != nil {
			t.Fatal(e)
		}
	}
	firstBucket := time.Now().Unix() / 3600
	keys := func(end int64) []string {
		var owned []string
		for i, uid := range ids {
			owned = append(owned, fmt.Sprintf("chatnet:auth:session:active:%d:%s", uid, sessions[i]))
			for bucket := firstBucket; bucket <= end; bucket++ {
				for _, scope := range []string{"place-review-write", "report"} {
					owned = append(owned, fmt.Sprintf("chatnet:rate:feed:%s:%d:%d", scope, bucket, uid))
				}
			}
		}
		return owned
	}
	if n, err := rdb.Exists(ctx, keys(firstBucket)...).Result(); err != nil || n != 0 {
		t.Fatal("place review fixture keys occupied", err)
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		owned := keys(time.Now().Unix() / 3600)
		if err := rdb.Del(cleanup, owned...).Err(); err != nil {
			t.Error("place review fixture cleanup", err)
			return
		}
		if n, err := rdb.Exists(cleanup, owned...).Result(); err != nil || n != 0 {
			t.Error("place review fixture keys remain", err)
		}
	}()
	place := "pr-" + uuid.NewString()
	exec("INSERT INTO places(id,name,kind,province_code,latitude,longitude,source) VALUES($1,'Review fixture','poi','01',21,105,'fixture')", place)
	defer db.Exec(context.Background(), "DELETE FROM places WHERE id=$1", place)
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.mountPlaces(mux)
	mux.Handle("POST /api/feed/reports", authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(s.reportFeed)))
	mux.Handle("GET /api/feed/moderation/reports", authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(s.listModerationReports)))
	mux.Handle("PATCH /api/feed/moderation/reports/{id}", authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(s.reviewModerationReport)))
	raw := func(actor int, method, path, body string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		req.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		return w
	}
	req := func(actor int, method, path, body string, status int) string {
		t.Helper()
		w := raw(actor, method, path, body)
		if w.Code != status {
			t.Fatalf("%d %s %s got %d want %d %s", actor, method, path, w.Code, status, w.Body.String())
		}
		return w.Body.String()
	}
	path := "/api/feed/places/" + place + "/reviews"
	own := path + "/me"
	check := func(actor, count int, avg float64) []placeReview {
		t.Helper()
		var v struct {
			ReviewCount   int
			AverageRating *float64
			Reviews       []placeReview
		}
		body := req(actor, "GET", path, "", 200)
		if json.Unmarshal([]byte(body), &v) != nil || v.ReviewCount != count || len(v.Reviews) != count || count == 0 && v.AverageRating != nil || count > 0 && (v.AverageRating == nil || *v.AverageRating != avg) {
			t.Fatal("reviews aggregate", body)
		}
		return v.Reviews
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'place',(SELECT to_jsonb(p) FROM places p WHERE id=$1),
 'reviews',(SELECT COALESCE(jsonb_agg(to_jsonb(v) ORDER BY id),'[]') FROM place_reviews v WHERE place_id=$1),
 'reports',(SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY id),'[]') FROM feed_reports r WHERE target_type='place_review' AND target_id IN (SELECT id FROM place_reviews WHERE place_id=$1)),
 'decisions',(SELECT COALESCE(jsonb_agg(to_jsonb(d) ORDER BY id),'[]') FROM moderation_decisions d WHERE target_type='place_review' AND target_id IN (SELECT id FROM place_reviews WHERE place_id=$1)))::text`, place).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	views := func() []string {
		t.Helper()
		return []string{req(0, "GET", path, "", 200), req(1, "GET", path, "", 200), req(2, "GET", path, "", 200)}
	}
	withCommitFault := func(table, change, predicate string, attempt func()) {
		t.Helper()
		name := fmt.Sprintf("place_review_commit_%d", ids[0])
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture place review commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", name, change, table, predicate, name))
		defer exec("DROP TRIGGER " + name + " ON " + table)
		attempt()
	}
	rollback := func(table, change, predicate string, attempt func()) {
		t.Helper()
		before, priorViews := snapshot(), views()
		withCommitFault(table, change, predicate, func() {
			attempt()
			if snapshot() != before || !slices.Equal(views(), priorViews) {
				t.Fatal("failed review operation changed durable data or rating projection")
			}
		})
	}
	check(0, 0, 0)
	req(0, "GET", "/api/feed/places/no-such-place/reviews", "", 404)
	req(0, "PUT", own, `{"rating":0}`, 400)
	req(0, "PUT", own, `{"rating":5,"comment":"No language"}`, 400)
	req(0, "PUT", own, `{"rating":5,"comment":"Bad language","originalLanguage":"zzz"}`, 400)
	rollback("place_reviews", "INSERT", fmt.Sprintf("NEW.place_id='%s' AND NEW.user_id=%d", place, ids[0]), func() {
		req(0, "PUT", own, `{"rating":5,"comment":"Good","originalLanguage":"EN"}`, 503)
	})
	replies := make(chan *httptest.ResponseRecorder, 2)
	for i := 0; i < 2; i++ {
		go func() { replies <- raw(0, "PUT", own, `{"rating":5,"comment":"Good","originalLanguage":"EN"}`) }()
	}
	var reviewID int64
	for i := 0; i < 2; i++ {
		w := <-replies
		var v placeReview
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &v) != nil || v.ID <= 0 || v.OriginalLanguage != "en" {
			t.Fatal(w.Code, w.Body.String())
		}
		if reviewID != 0 && reviewID != v.ID {
			t.Fatal("duplicate review")
		}
		reviewID = v.ID
	}
	check(2, 1, 5)
	req(1, "PUT", own, `{"rating":3}`, 200)
	check(2, 2, 4)
	rollback("place_reviews", "UPDATE", fmt.Sprintf("NEW.id=%d AND NEW.rating=1", reviewID), func() {
		req(0, "PUT", own, `{"rating":1,"comment":"Updated","originalLanguage":"vi"}`, 503)
	})
	req(0, "PUT", own, `{"rating":1,"comment":"Updated","originalLanguage":"vi"}`, 200)
	check(2, 2, 2)
	for _, pair := range [][2]int64{{ids[0], ids[2]}, {ids[2], ids[0]}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
		if v := check(2, 1, 3); v[0].UserID != ids[1] {
			t.Fatal("blocked review visible")
		}
		req(2, "POST", "/api/feed/reports", fmt.Sprintf(`{"targetType":"place_review","targetId":%d,"reason":"Abusive review"}`, reviewID), 404)
		exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1])
	}
	rollback("place_reviews", "DELETE", fmt.Sprintf("OLD.place_id='%s' AND OLD.user_id=%d", place, ids[1]), func() {
		req(1, "DELETE", own, "", 503)
	})
	req(1, "DELETE", own, "", 204)
	check(2, 1, 1)
	req(1, "PUT", own, `{"rating":3}`, 200)
	var page struct {
		Reviews    []placeReview
		NextBefore *int64
	}
	body := req(2, "GET", path+"?limit=1", "", 200)
	if json.Unmarshal([]byte(body), &page) != nil || len(page.Reviews) != 1 || page.NextBefore == nil {
		t.Fatal(body)
	}
	body = req(2, "GET", path+fmt.Sprintf("?limit=1&before=%d", *page.NextBefore), "", 200)
	if json.Unmarshal([]byte(body), &page) != nil || len(page.Reviews) != 1 || page.Reviews[0].ID != reviewID || page.NextBefore != nil {
		t.Fatal(body)
	}
	report := fmt.Sprintf(`{"targetType":"place_review","targetId":%d,"reason":"Abusive review"}`, reviewID)
	rollback("feed_reports", "INSERT", fmt.Sprintf("NEW.target_type='place_review' AND NEW.target_id=%d", reviewID), func() {
		req(2, "POST", "/api/feed/reports", report, 500)
	})
	req(2, "POST", "/api/feed/reports", report, 201)
	req(2, "GET", "/api/feed/moderation/reports", "", 403)
	exec("INSERT INTO feed_moderators(user_id) VALUES($1)", ids[1])
	queue := req(1, "GET", "/api/feed/moderation/reports", "", 200)
	var entries []moderationReport
	if json.Unmarshal([]byte(queue), &entries) != nil {
		t.Fatal(queue)
	}
	var moderationID int64
	for _, v := range entries {
		if v.TargetType == "place_review" && v.TargetID == reviewID && v.Preview == "Updated" {
			moderationID = v.ID
		}
	}
	if moderationID == 0 {
		t.Fatal("missing moderation review preview", queue)
	}
	channels := []string{authx.UserChannel(ids[0]), authx.UserChannel(ids[1]), authx.UserChannel(ids[2])}
	sub := rdb.Subscribe(ctx, channels...)
	defer sub.Close()
	for range channels {
		if _, err := sub.Receive(ctx); err != nil {
			t.Fatal(err)
		}
	}
	checkEvents := func(want bool) {
		t.Helper()
		wait, stop := context.WithTimeout(ctx, 3*time.Second)
		defer stop()
		marker := "review-fixture-" + uuid.NewString()
		if n, err := rdb.Publish(wait, channels[0], marker).Result(); err != nil || n != 1 {
			t.Fatalf("marker subscribers=%d err=%v", n, err)
		}
		seen := false
		for {
			msg, err := sub.ReceiveMessage(wait)
			if err != nil {
				t.Fatal(err)
			}
			if msg.Channel == channels[0] && msg.Payload == marker {
				break
			}
			if !want || seen || msg.Channel != channels[0] || msg.Payload != `{"type":"feed.notification.updated","conversationId":0}` {
				t.Fatal("unexpected or duplicate review moderation event")
			}
			seen = true
		}
		if seen != want {
			t.Fatal("missing author moderation event")
		}
	}
	reviewPath := fmt.Sprintf("/api/feed/moderation/reports/%d", moderationID)
	rollback("moderation_decisions", "INSERT", fmt.Sprintf("NEW.target_type='place_review' AND NEW.target_id=%d", reviewID), func() {
		req(1, "PATCH", reviewPath, `{"decision":"remove"}`, 500)
		checkEvents(false)
	})
	req(1, "PATCH", fmt.Sprintf("/api/feed/moderation/reports/%d", moderationID), `{"decision":"remove"}`, 200)
	checkEvents(true)
	check(2, 1, 3)
	check(0, 1, 3)
	req(0, "PUT", own, `{"rating":5}`, 409)
	rollback("place_reviews", "UPDATE", fmt.Sprintf("NEW.id=%d AND NEW.removed_at IS NOT NULL AND NEW.comment=''", reviewID), func() {
		req(0, "DELETE", own, "", 503)
		checkEvents(false)
	})
	req(0, "DELETE", own, "", 204)
	checkEvents(false)
	var cleared, removed bool
	if err := db.QueryRow(ctx, "SELECT comment='' AND original_language='',removed_at IS NOT NULL FROM place_reviews WHERE id=$1", reviewID).Scan(&cleared, &removed); err != nil || !cleared || !removed {
		t.Fatal("moderation tombstone lost or retained text", err)
	}

	req(0, "PUT", own, `{"rating":5}`, 409)
	req(2, "POST", "/api/feed/reports", report, 404)
	for i := 0; i < 20; i++ {
		req(2, "PUT", own, `{"rating":4}`, 200)
	}
	req(2, "PUT", own, `{"rating":4}`, 429)
}
