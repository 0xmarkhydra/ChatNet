package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"sync"
	"testing"
	"time"

	contactsdomain "chatnet/cmd/chat/internal/contacts"
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestPrivacyIntegration(t *testing.T) {
	dbURL, redisAddr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dbURL == "" || redisAddr == "" {
		t.Skip("set CHATNET_TEST_DATABASE_URL and CHATNET_TEST_REDIS_ADDR for integration tests")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dbURL)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: redisAddr})
	defer rdb.Close()
	const secret = "privacy-recovery-fixture"
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	ids := make([]int64, 2)
	names := make([]string, 2)
	emails := make([]string, 2)
	tokens := make([]string, 3)
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, sql, args...); e != nil {
			t.Fatal(e)
		}
	}
	session := func(id int64, name string) (string, string) {
		t.Helper()
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", sid+"-fixture", id, sid)
		token, e := authx.Sign(secret, id, name, name, sid)
		if e != nil {
			t.Fatal(e)
		}
		return token, sid
	}
	for i := range ids {
		names[i] = fmt.Sprintf("privacy_%d_%d", time.Now().UnixNano(), i)
		emails[i] = names[i] + "@example.invalid"
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
            VALUES($1,$2,'!',$2) RETURNING id`, emails[i], names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(ctx, "DELETE FROM users WHERE id=$1", ids[i])
		var sid string
		tokens[i], sid = session(ids[i], names[i])
		defer rdb.Del(context.Background(), fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[i], sid), fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[i], sid))
		if i == 1 {
			tokens[2], sid = session(ids[i], names[i])
			defer rdb.Del(context.Background(), fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[i], sid), fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[i], sid))
		}
	}
	call := func(actor int, method, endpoint string, handler http.HandlerFunc, body []byte, targetID int64) *httptest.ResponseRecorder {
		t.Helper()
		request := httptest.NewRequest(method, endpoint, bytes.NewReader(body)).WithContext(ctx)
		request.Header.Set("Authorization", "Bearer "+tokens[actor])
		if targetID != 0 {
			request.SetPathValue("id", fmt.Sprint(targetID))
		}
		recorder := httptest.NewRecorder()
		authx.CachedSessionMiddleware(secret, db, rdb, handler).ServeHTTP(recorder, request)
		return recorder
	}
	edit := func(visibility userPrivacy) {
		t.Helper()
		body, err := json.Marshal(visibility)
		if err != nil {
			t.Fatal(err)
		}
		res := call(1, "PUT", "/api/privacy", s.updatePrivacy, body, 0)
		if res.Code != 200 {
			t.Fatalf("update privacy: %d %s", res.Code, res.Body.String())
		}
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if e := db.QueryRow(ctx, `SELECT COALESCE(jsonb_agg(to_jsonb(u) ORDER BY id),'[]')::text FROM users u WHERE id=ANY($1)`, ids).Scan(&state); e != nil {
			t.Fatal(e)
		}
		return state
	}
	views := func() [3]string {
		t.Helper()
		var result [3]string
		for actor := range result {
			w := call(actor, "GET", "/api/privacy", s.getPrivacy, nil, 0)
			if w.Code != 200 || w.Header().Get("Cache-Control") != "no-store" {
				t.Fatal("privacy view failed", w.Code)
			}
			result[actor] = w.Body.String()
		}
		return result
	}
	fault := func(next userPrivacy) {
		t.Helper()
		before, prior := snapshot(), views()
		name := fmt.Sprintf("privacy_commit_%d", ids[1])
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture privacy commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER UPDATE ON users DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.id=%d) EXECUTE FUNCTION %s()", name, ids[1], name))
		defer exec("DROP TRIGGER " + name + " ON users")
		body, e := json.Marshal(next)
		if e != nil {
			t.Fatal(e)
		}
		w := call(2, "PUT", "/api/privacy", s.updatePrivacy, body, 0)
		if w.Code != 500 || snapshot() != before || views() != prior {
			t.Fatal("failed privacy write changed durable state or views", w.Code)
		}
	}
	privacy := userPrivacy{SearchableByUsername: false, SearchableByName: false, SearchableByEmail: false, AllowFriendRequests: false, ShowOnlineStatus: false}
	fault(privacy)
	edit(privacy)
	privacy.WhoCanMessage = "everyone"
	res := call(1, "GET", "/api/privacy", s.getPrivacy, nil, 0)
	var saved userPrivacy
	if res.Code != 200 || json.Unmarshal(res.Body.Bytes(), &saved) != nil || saved != privacy {
		t.Fatalf("privacy settings not persisted: %d %s", res.Code, res.Body.String())
	}
	if got := res.Header().Get("Cache-Control"); got != "no-store" {
		t.Fatalf("privacy caching enabled: %s", got)
	}
	if err := rdb.Set(ctx, presenceKey(ids[1]), "online", time.Minute).Err(); err != nil {
		t.Fatal(err)
	}
	defer rdb.Del(ctx, presenceKey(ids[1]))
	search := func(query string) []map[string]any {
		t.Helper()
		res := call(0, "GET", "/api/users/search?q="+url.QueryEscape(query), s.searchUsers, nil, 0)
		if res.Code != 200 {
			t.Fatalf("search status=%d %s", res.Code, res.Body.String())
		}
		var users []map[string]any
		if err := json.Unmarshal(res.Body.Bytes(), &users); err != nil {
			t.Fatal(err)
		}
		return users
	}
	if users := search(names[1]); len(users) != 0 {
		t.Fatalf("hidden user leaked via username: %+v", users)
	}
	if users := search(emails[1]); len(users) != 0 {
		t.Fatalf("hidden user leaked via email: %+v", users)
	}
	res = call(0, "POST", "/api/friends/test", s.sendFriendRequest, nil, ids[1])
	if res.Code != http.StatusForbidden {
		t.Fatalf("disabled invites bypass: %d %s", res.Code, res.Body.String())
	}
	var count int
	if err := db.QueryRow(ctx, "SELECT COUNT(*) FROM friend_connections WHERE user_low=LEAST($1::bigint,$2::bigint) AND user_high=GREATEST($1::bigint,$2::bigint)", ids[0], ids[1]).Scan(&count); err != nil || count != 0 {
		t.Fatalf("blocked invite inserted relation: %d %v", count, err)
	}
	privacy.SearchableByUsername = true
	privacy.SearchableByEmail = true
	privacy.AllowFriendRequests = true
	fault(privacy)
	if len(search(names[1])) != 0 || len(search(emails[1])) != 0 {
		t.Fatal("failed opt-in made account discoverable")
	}
	if w := call(0, "POST", "/api/friends/test", s.sendFriendRequest, nil, ids[1]); w.Code != 403 {
		t.Fatal("failed opt-in allowed invitation", w.Code)
	}
	edit(privacy)
	matches := search(emails[1])
	if len(matches) != 1 || matches[0]["online"] != false {
		t.Fatalf("email exact match or presence privacy failed: %+v", matches)
	}
	if _, ok := matches[0]["email"]; ok {
		t.Fatal("email address disclosed in search result")
	}
	res = call(0, "POST", "/api/friends/test", s.sendFriendRequest, nil, ids[1])
	if res.Code != 200 {
		t.Fatalf("allowed friend invite failed: %d %s", res.Code, res.Body.String())
	}
	res = call(1, "POST", "/api/friends/test/accept", s.acceptFriendRequest, nil, ids[0])
	if res.Code != 200 {
		t.Fatalf("accepted friend invite failed: %d %s", res.Code, res.Body.String())
	}
	res = call(0, "GET", "/api/friends", s.listFriends, nil, 0)
	var friends []contactsdomain.FriendConnection
	if res.Code != 200 || json.Unmarshal(res.Body.Bytes(), &friends) != nil || len(friends) != 1 || friends[0].Online {
		t.Fatalf("accepted friends leaked presence: %d %s", res.Code, res.Body.String())
	}

	// A missing field must not silently become false and overwrite all settings.
	res = call(1, "PUT", "/api/privacy", s.updatePrivacy, []byte(`{"showOnlineStatus":true}`), 0)
	if res.Code != http.StatusBadRequest {
		t.Fatalf("partial privacy payload accepted: %d %s", res.Code, res.Body.String())
	}
	res = call(0, "POST", "/api/conversations/direct", s.createDirect,
		[]byte(fmt.Sprintf(`{"username":%q}`, names[1])), 0)
	if res.Code != http.StatusCreated {
		t.Fatalf("create direct: %d %s", res.Code, res.Body.String())
	}
	var direct conversation
	if json.Unmarshal(res.Body.Bytes(), &direct) != nil || direct.ID == 0 || direct.Online {
		t.Fatalf("direct creation leaked hidden presence: %s", res.Body.String())
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", direct.ID)
	// Parallel direct creation from both accounts must reuse the same conversation.
	var wg sync.WaitGroup
	failures := make(chan string, 12)
	for i := 0; i < 12; i++ {
		wg.Add(1)
		go func(index int) {
			defer wg.Done()
			actor := index % 2
			target := names[1-actor]
			w := call(actor, "POST", "/api/conversations/direct", s.createDirect,
				[]byte(fmt.Sprintf(`{"username":%q}`, target)), 0)
			var current conversation
			if w.Code != http.StatusCreated || json.Unmarshal(w.Body.Bytes(), &current) != nil || current.ID != direct.ID {
				failures <- fmt.Sprintf("parallel direct: %d %s", w.Code, w.Body.String())
			}
		}(i)
	}
	wg.Wait()
	close(failures)
	for failure := range failures {
		t.Error(failure)
	}
	var duplicates int
	if err := db.QueryRow(ctx, "SELECT COUNT(*) FROM conversations WHERE direct_key=$1", directKey(ids[0], ids[1])).Scan(&duplicates); err != nil || duplicates != 1 {
		t.Fatalf("concurrent direct duplicated conversations: count=%d err=%v", duplicates, err)
	}
	res = call(0, "GET", "/api/conversations", s.listConversations, nil, 0)
	var conversations []conversation
	if res.Code != http.StatusOK || json.Unmarshal(res.Body.Bytes(), &conversations) != nil ||
		len(conversations) != 1 || conversations[0].Online {
		t.Fatalf("direct list leaked hidden presence: %d %s", res.Code, res.Body.String())
	}
	var groupID int64
	err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','Privacy test',$1) RETURNING id", ids[0]).Scan(&groupID)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", groupID)
	for i, userID := range ids {
		role := "member"
		if i == 0 {
			role = "owner"
		}
		if _, err = db.Exec(ctx, "INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,$3)", groupID, userID, role); err != nil {
			t.Fatal(err)
		}
	}
	members, err := s.groupMembers(ctx, groupID, ids[0])
	if err != nil || len(members) != 2 {
		t.Fatalf("group members error: %+v %v", members, err)
	}
	for _, member := range members {
		if member.ID == ids[1] && member.Online {
			t.Fatal("group members exposed hidden online status")
		}
	}
	// Nearby discovery is an independent opt-in; it must not override the online privacy switch.
	location := []byte(`{"latitude":10.762622,"longitude":106.660172,"radiusKm":5}`)
	res = call(1, "POST", "/api/users/nearby", s.findNearby, location, 0)
	if res.Code != http.StatusOK {
		t.Fatalf("enable nearby for user B: %d %s", res.Code, res.Body.String())
	}
	res = call(0, "POST", "/api/users/nearby", s.findNearby, location, 0)
	if res.Code != http.StatusOK {
		t.Fatalf("nearby search for user A: %d %s", res.Code, res.Body.String())
	}
	var nearby struct {
		Users []struct {
			ID     int64 `json:"id"`
			Online bool  `json:"online"`
		} `json:"users"`
	}
	if err := json.Unmarshal(res.Body.Bytes(), &nearby); err != nil {
		t.Fatal(err)
	}
	nearbyFound := false
	for _, u := range nearby.Users {
		if u.ID == ids[1] {
			nearbyFound = true
			if u.Online {
				t.Fatal("nearby revealed hidden online status")
			}
		}
	}
	if !nearbyFound {
		t.Fatalf("nearby opted-in user absent: %s", res.Body.String())
	}
	defer func() {
		for actor, userID := range ids {
			_ = call(actor, "DELETE", "/api/users/nearby", s.stopNearby, nil, 0)
			_ = rdb.Del(ctx, "chatnet:nearby:rate:"+fmt.Sprint(userID)).Err()
		}
	}()

	privacy.ShowOnlineStatus = true
	fault(privacy)
	w := call(0, "GET", "/api/friends", s.listFriends, nil, 0)
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &friends) != nil || len(friends) != 1 || friends[0].Online {
		t.Fatal("failed presence opt-in exposed online state")
	}
	edit(privacy)
	res = call(0, "GET", "/api/friends", s.listFriends, nil, 0)
	if json.Unmarshal(res.Body.Bytes(), &friends) != nil || len(friends) != 1 || !friends[0].Online {
		t.Fatalf("friend presence not enabled after opt-in: %d %s", res.Code, res.Body.String())
	}
	res = call(0, "GET", "/api/conversations", s.listConversations, nil, 0)
	if res.Code != http.StatusOK || json.Unmarshal(res.Body.Bytes(), &conversations) != nil {
		t.Fatalf("cannot list conversations: %d %s", res.Code, res.Body.String())
	}
	var directVisible bool
	for _, c := range conversations {
		if c.ID == direct.ID {
			directVisible = c.Online
		}
	}
	if !directVisible {
		t.Fatalf("opted-in presence missing from direct list: %s", res.Body.String())
	}
	members, err = s.groupMembers(ctx, groupID, ids[0])
	if err != nil {
		t.Fatal(err)
	}
	var groupVisible bool
	for _, member := range members {
		if member.ID == ids[1] {
			groupVisible = member.Online
		}
	}
	if !groupVisible {
		t.Fatal("opted-in presence missing from group members")
	}
	// INC-P0-04: a block in either direction hides presence both ways.
	if _, err := db.Exec(ctx, "UPDATE users SET show_online_status=TRUE WHERE id=$1", ids[0]); err != nil {
		t.Fatal(err)
	}
	if err := rdb.Set(ctx, presenceKey(ids[0]), "1", time.Minute).Err(); err != nil {
		t.Fatal(err)
	}
	defer rdb.Del(context.Background(), presenceKey(ids[0]))
	onlineFor := func(viewer, other int64) bool {
		t.Helper()
		members, err := s.groupMembers(ctx, groupID, viewer)
		if err != nil {
			t.Fatal(err)
		}
		for _, member := range members {
			if member.ID == other {
				return member.Online
			}
		}
		t.Fatalf("member %d missing", other)
		return false
	}
	if !onlineFor(ids[0], ids[1]) || !onlineFor(ids[1], ids[0]) {
		t.Fatal("both members must see each other online before a block")
	}
	for _, block := range [][2]int64{{ids[0], ids[1]}, {ids[1], ids[0]}} {
		if _, err := db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", block[0], block[1]); err != nil {
			t.Fatal(err)
		}
		if onlineFor(ids[0], ids[1]) || onlineFor(ids[1], ids[0]) {
			t.Fatalf("block %d->%d still shows presence in the group", block[0], block[1])
		}
		if _, err := db.Exec(ctx, "DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", block[0], block[1]); err != nil {
			t.Fatal(err)
		}
	}
	// A new nearby search after the rate window reflects B's current opt-in.
	if err := rdb.Del(ctx, "chatnet:nearby:rate:"+fmt.Sprint(ids[0])).Err(); err != nil {
		t.Fatal(err)
	}
	res = call(0, "POST", "/api/users/nearby", s.findNearby, location, 0)
	if res.Code != http.StatusOK || json.Unmarshal(res.Body.Bytes(), &nearby) != nil {
		t.Fatalf("nearby search after privacy update: %d %s", res.Code, res.Body.String())
	}
	nearbyVisible := false
	for _, u := range nearby.Users {
		if u.ID == ids[1] {
			nearbyVisible = u.Online
		}
	}
	if !nearbyVisible {
		t.Fatalf("opted-in nearby online status missing: %s", res.Body.String())
	}
	privacy.WhoCanMessage = "friends"
	edit(privacy)
	oldClient := privacy
	oldClient.WhoCanMessage = ""
	oldClient.SearchableByName = true
	body, e := json.Marshal(oldClient)
	if e != nil {
		t.Fatal(e)
	}
	if w := call(2, "PUT", "/api/privacy", s.updatePrivacy, body, 0); w.Code != 200 {
		t.Fatal("legacy privacy write", w.Code)
	}
	got := views()
	var legacySaved userPrivacy
	oldClient.WhoCanMessage = "friends"
	if json.Unmarshal([]byte(got[1]), &legacySaved) != nil || legacySaved != oldClient || got[1] != got[2] {
		t.Fatal("legacy device cleared newer whoCanMessage preference")
	}
	beforeMigration := snapshot()
	if e := database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	if snapshot() != beforeMigration || views() != got {
		t.Fatal("migration replay changed privacy settings")
	}
}
