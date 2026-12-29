package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestTravelRealtimeIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("disposable PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	cfg, err := disposableFeedReactionDBConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	s := &server{db: db, redis: rdb}
	var ids [3]int64
	var names, tokens [3]string
	start := time.Now()
	defer func() {
		clean, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		var keys []string
		for _, id := range ids {
			if id == 0 {
				continue
			}
			for _, scope := range []string{"travel-memories-write", "travel-private-write", "travel-note-write", "travel-trip", "travel-member-write", "travel-stage-write", "travel-invite-write", "post"} {
				window := int64(60)
				if scope == "post" {
					window = 600
				}
				for bucket := start.Unix() / window; bucket <= time.Now().Unix()/window; bucket++ {
					keys = append(keys, fmt.Sprintf("chatnet:rate:feed:%s:%d:%d", scope, bucket, id))
				}
			}
		}
		if len(keys) > 0 {
			if err := rdb.Del(clean, keys...).Err(); err != nil {
				t.Error(err)
			}
		}
	}()
	for i := range ids {
		names[i] = fmt.Sprintf("travel_rt_%d_%d", time.Now().UnixNano(), i)
		if err := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'test',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign("travel-realtime-test", ids[i], names[i], names[i])
		if err != nil {
			t.Fatal(err)
		}
	}
	sub := rdb.Subscribe(ctx, authx.UserChannel(ids[0]), authx.UserChannel(ids[1]), authx.UserChannel(ids[2]))
	defer sub.Close()
	for range ids {
		if _, err := sub.Receive(ctx); err != nil {
			t.Fatal(err)
		}
	}
	expectEvents := func(scope string, actors, noticeActors []int) {
		t.Helper()
		type expected struct{ channel, payload string }
		wanted := map[expected]bool{}
		for _, i := range actors {
			wanted[expected{authx.UserChannel(ids[i]), fmt.Sprintf(`{"type":"travel.updated","conversationId":0,"travelScope":%q}`, scope)}] = true
		}
		for _, i := range noticeActors {
			wanted[expected{authx.UserChannel(ids[i]), `{"type":"feed.notification.updated","conversationId":0}`}] = true
		}
		// All invalidations above complete their Redis publishes before the
		// handler returns. A marker on this subscription orders the exact
		// recipient assertions without a fixed quiet-period sleep.
		marker := "travel-realtime-fixture-" + uuid.NewString()
		wait, stop := context.WithTimeout(ctx, 2*time.Second)
		defer stop()
		markerChannel := authx.UserChannel(ids[0])
		if n, err := rdb.Publish(wait, markerChannel, marker).Result(); err != nil || n != 1 {
			t.Fatalf("marker subscribers=%d: %v", n, err)
		}
		for {
			msg, err := sub.ReceiveMessage(wait)
			if err != nil {
				t.Fatalf("missing event or marker for %s: %v; pending %v", scope, err, wanted)
			}
			if msg.Channel == markerChannel && msg.Payload == marker {
				break
			}
			key := expected{msg.Channel, msg.Payload}
			if !wanted[key] {
				t.Fatalf("unexpected or duplicate event: %v", msg)
			}
			delete(wanted, key)
		}
		if len(wanted) != 0 {
			t.Fatalf("missing recipients for %s: %v", scope, wanted)
		}
	}
	expect := func(scope string, actors ...int) { t.Helper(); expectEvents(scope, actors, nil) }
	mux := http.NewServeMux()
	mux.HandleFunc("POST /api/posts", s.create)
	mux.HandleFunc("POST /api/feed/travel/me/memories", s.saveTravelMemories)
	mux.HandleFunc("DELETE /api/feed/travel/me/memories/{id}", s.deleteTravelMemory)
	mux.HandleFunc("PATCH /api/posts/{id}", s.editPost)
	mux.HandleFunc("DELETE /api/posts/{id}", s.deletePost)
	mux.HandleFunc("PUT /api/feed/travel/me/wishes/{code}", s.changeTravelWish)
	mux.HandleFunc("PUT /api/feed/travel/me/notes/{id}", s.putTravelNote)
	mux.HandleFunc("PUT /api/feed/travel/me/journal/{id}", s.travelNoteWrite)
	mux.HandleFunc("PUT /api/feed/travel/me/import/{id}", s.importTravelLocal)
	mux.HandleFunc("PUT /api/feed/travel/me/trips/{id}", s.putTravelTrip)
	mux.HandleFunc("DELETE /api/feed/travel/me/trips/{id}", s.deleteTravelTrip)
	mux.HandleFunc("PUT /api/feed/travel/me/trips/{id}/members/{username}", s.travelMemberWrite)
	mux.HandleFunc("PUT /api/feed/travel/me/invitations/{username}/{id}", s.travelInvitationWrite)
	mux.HandleFunc("PUT /api/feed/travel/me/trips/{id}/stages/{item}", s.travelStageWrite)
	mux.HandleFunc("DELETE /api/feed/travel/me/trips/{id}/members/{username}", s.travelMemberWrite)
	handler := authx.Middleware("travel-realtime-test", mux)
	request := func(actor int, method, path, body string, status int) *httptest.ResponseRecorder {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body))
		req.Header.Set("Authorization", "Bearer "+tokens[actor])
		if method == "POST" {
			req.Header.Set("Idempotency-Key", "travel-realtime-"+names[actor])
		}
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, req)
		if w.Code != status {
			t.Fatalf("%s %s: got %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w
	}
	const base = "/api/feed/travel/me"
	t.Run("private album invalidates only the owner", func(t *testing.T) {
		configureAlbumTestStore(t, s)
		defer func() { s.storage = nil }()
		ref := fmt.Sprintf("s3://album/chatnet/feed/%d/secret.jpg", ids[0])
		request(0, "POST", base+"/memories", fmt.Sprintf(`{"place":"private","attachments":[{"name":"secret.jpg","storageRef":"%s"}]}`, ref), 204)
		expect(travelScopeResources, 0)
		var id string
		if err := db.QueryRow(ctx, "SELECT id::text FROM travel_memories WHERE user_id=$1", ids[0]).Scan(&id); err != nil {
			t.Fatal(err)
		}
		request(1, "DELETE", base+"/memories/"+id, "", 204)
		expect(travelScopeResources)
		request(0, "DELETE", base+"/memories/"+id, "", 204)
		expect(travelScopeResources, 0)
	})
	request(0, "PUT", base+"/wishes/JP", "", 204)
	expect(travelScopeWishes, 0)
	request(0, "PUT", base+"/wishes/JP", "", 204)
	expect(travelScopeWishes)
	note := uuid.NewString()
	request(0, "PUT", base+"/notes/"+note+"?version=new", `{"content":"secret"}`, 200)
	expect(travelScopeJournal, 0)
	request(0, "PUT", base+"/notes/"+note+"?version=new", `{"content":"duplicate"}`, 409)
	expect(travelScopeJournal)
	request(0, "PUT", base+"/journal/"+uuid.NewString()+"?version=new", `{"day":"2026-12-16","note":"secret","shared":false}`, 204)
	expect(travelScopeJournal, 0)
	receipt := base + "/import/" + uuid.NewString()
	request(0, "PUT", receipt, `{"notes":[],"codes":["VN"]}`, 204)
	expect(travelScopePrivate, 0)
	request(0, "PUT", receipt, `{"notes":[],"codes":["VN"]}`, 204)
	expect(travelScopePrivate)
	tripID := uuid.NewString()
	trip := base + "/trips/" + tripID
	request(0, "PUT", trip, `{"title":"Trip","destination":"Hanoi","startDate":"2026-12-15","endDate":"2026-12-17","shared":true}`, 200)
	expect(travelScopeTrips, 0)
	member := trip + "/members/" + names[1]
	request(0, "PUT", member, "{}", 204)
	expectEvents(travelScopeResources, []int{0, 1}, []int{1})
	stage := trip + "/stages/" + uuid.NewString()
	stageBody := `{"day":"2026-12-15","note":"Day one"}`
	request(0, "PUT", stage, stageBody, 204)
	expect(travelScopeResources, 0)
	request(1, "PUT", base+"/invitations/"+names[0]+"/"+tripID, "{}", 204)
	expectEvents(travelScopeResources, []int{0, 1}, []int{0})
	request(0, "PUT", stage, stageBody, 204)
	expect(travelScopeResources, 0, 1)
	request(0, "DELETE", member, "", 204)
	expect(travelScopeResources, 0, 1)
	request(0, "PUT", stage, stageBody, 204)
	expect(travelScopeResources, 0)
	// Existing and pending members must refresh on trip edits and deletion.
	request(0, "PUT", member, "{}", 204)
	expectEvents(travelScopeResources, []int{0, 1}, []int{1})
	request(1, "PUT", base+"/invitations/"+names[0]+"/"+tripID, "{}", 204)
	expectEvents(travelScopeResources, []int{0, 1}, []int{0})
	request(0, "PUT", trip+"/members/"+names[2], "{}", 204)
	expectEvents(travelScopeResources, []int{0, 2}, []int{2})
	request(0, "PUT", trip, `{"title":"Updated trip","destination":"Hanoi","startDate":"2026-12-15","endDate":"2026-12-17","shared":true}`, 200)
	expect(travelScopeTrips, 0, 1, 2)
	if _, err := db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[0], ids[2]); err != nil {
		t.Fatal(err)
	}
	request(2, "DELETE", trip, "", 204)
	expect(travelScopeTrips)
	request(0, "DELETE", trip, "", 204)
	expect(travelScopeTrips, 0, 1)
	request(0, "DELETE", trip, "", 204)
	expect(travelScopeTrips)
	var remaining int
	if err := db.QueryRow(ctx, "SELECT count(*) FROM travel_trip_members WHERE user_id=$1 AND trip_id=$2", ids[0], tripID).Scan(&remaining); err != nil || remaining != 0 {
		t.Fatalf("cascade deletion: remaining=%d, err=%v", remaining, err)
	}
	postBody := `{"content":"📍 Hanoi","visibility":"private","attachments":[]}`
	created := request(0, "POST", "/api/posts", postBody, 201)
	expect(travelScopePosts, 0)
	var saved post
	if err := json.Unmarshal(created.Body.Bytes(), &saved); err != nil || saved.ID == 0 {
		t.Fatalf("invalid post: %s", created.Body.String())
	}
	request(0, "POST", "/api/posts", postBody, 201)
	expect(travelScopePosts)
	postPath := fmt.Sprintf("/api/posts/%d", saved.ID)
	request(0, "PATCH", postPath, `{"content":"Updated check-in","visibility":"private"}`, 200)
	expect(travelScopePosts, 0)
	request(2, "DELETE", postPath, "", 404)
	expect(travelScopePosts)
	request(0, "DELETE", postPath, "", 204)
	expect(travelScopePosts, 0)
	// Cancelled HTTP requests must not suppress notification of committed writes.
	canceled, stop := context.WithCancel(ctx)
	stop()
	s.publishTravelUpdate(canceled, travelScopeWishes, ids[0], ids[0], 0)
	expect(travelScopeWishes, 0)

	// Independent connections for the same account both receive the invalidation.
	deviceA := rdb.Subscribe(ctx, authx.UserChannel(ids[0]))
	defer deviceA.Close()
	deviceB := rdb.Subscribe(ctx, authx.UserChannel(ids[0]))
	defer deviceB.Close()
	for _, device := range []*redis.PubSub{deviceA, deviceB} {
		if _, err := device.Receive(ctx); err != nil {
			t.Fatal(err)
		}
	}
	s.publishTravelUpdate(ctx, travelScopeJournal, ids[0])
	for _, device := range []*redis.PubSub{deviceA, deviceB} {
		wait, cancel := context.WithTimeout(ctx, 2*time.Second)
		msg, err := device.ReceiveMessage(wait)
		cancel()
		if err != nil || msg.Payload != `{"type":"travel.updated","conversationId":0,"travelScope":"journal"}` {
			t.Fatalf("device did not receive journal invalidation: %v %v", msg, err)
		}
	}
}
