package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"maps"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestNotificationCenterIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	t.Cleanup(cancel)
	cfg, e := disposableFeedReactionDBConfig(dsn)
	if e != nil {
		t.Fatal(e)
	}
	db, e := pgxpool.NewWithConfig(ctx, cfg)
	if e != nil {
		t.Fatal(e)
	}
	t.Cleanup(db.Close)
	for range 2 {
		if e = database.Migrate(ctx, db); e != nil {
			t.Fatal(e)
		}
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	t.Cleanup(func() {
		if err := rdb.Close(); err != nil {
			t.Error(err)
		}
	})
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	var ids [4]int64
	var tokens [5]string
	const secret = "notification-center-fixture"
	makeSession := func(actor, device int, name string) {
		t.Helper()
		sid := uuid.NewString()
		if _, err := db.Exec(ctx, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+interval '1 hour',$3::uuid)", name+"-"+sid, ids[actor], sid); err != nil {
			t.Fatal(err)
		}
		token, err := authx.Sign(secret, ids[actor], name, name, sid)
		if err != nil {
			t.Fatal(err)
		}
		tokens[device] = token
		active := fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[actor], sid)
		revoked := fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[actor], sid)
		if n, err := rdb.Exists(ctx, active, revoked).Result(); err != nil || n != 0 {
			t.Fatal("fixture cache occupied", err)
		}
		t.Cleanup(func() {
			c, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if err := rdb.Del(c, active, revoked).Err(); err != nil {
				t.Error(err)
			}
		})
	}
	// Cache cleanups are t.Cleanup; keep the client alive through them.
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("center_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		uid := ids[i]
		defer func() {
			c, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if _, err := db.Exec(c, "DELETE FROM users WHERE id=$1", uid); err != nil {
				t.Error(err)
			}
		}()
		makeSession(i, i, name)
		if i == 0 {
			makeSession(i, 4, name)
		}
	}
	exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES($1,$2,$2,'pending'),($1,$3,$1,'accepted'),($2,$3,$2,'accepted')", ids[0], ids[1], ids[2])
	var post, notice int64
	if e = db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility) VALUES($1,'fixture','public') RETURNING id", ids[1]).Scan(&post); e != nil {
		t.Fatal(e)
	}
	notice = 1_000_000_000_000 + time.Now().UnixNano()%1_000_000_000
	exec("INSERT INTO post_mentions(id,post_id,user_id,created_at) VALUES($1,$2,$3,NOW()-INTERVAL '1 minute')", notice, post, ids[0])
	exec("INSERT INTO friend_request_events(id,sender_id,recipient_id,created_at) VALUES($1,$2,$3,NOW())", notice, ids[1], ids[0])
	trip := uuid.NewString()
	exec("INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2::uuid,'fixture','fixture','2026-12-24','2026-12-25')", ids[1], trip)
	exec("INSERT INTO travel_trip_members(user_id,trip_id,member_id) VALUES($1,$2::uuid,$3)", ids[1], trip, ids[0])
	exec("INSERT INTO travel_notifications(trip_owner_id,trip_id,user_id,actor_id,kind,created_at) VALUES($1,$2::uuid,$3,$1,'travel_invite',NOW()-INTERVAL '2 minutes')", ids[1], trip, ids[0])
	s := &server{db: db, redis: rdb}
	mux := http.NewServeMux()
	for pattern, h := range map[string]http.HandlerFunc{"GET /api/feed/notifications": s.notificationCenter, "POST /api/feed/notifications/read-all": s.readNotificationCenter, "POST /api/feed/notifications/{source}/{id}/read": s.readNotificationCenter, "GET /api/feed/mentions": s.listPostMentions} {
		mux.Handle(pattern, authx.CachedSessionMiddleware(secret, db, rdb, h))
	}
	for _, action := range []string{"read", "unread", "hide"} {
		mux.Handle("POST /api/feed/mentions/{id}/"+action, authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			s.updateNotificationState(w, r, action, false)
		})))
	}
	mux.Handle("POST /api/feed/mentions/read-all", authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		s.updateNotificationState(w, r, "read", true)
	})))
	const path = "/api/feed/notifications"
	callWithT := func(t *testing.T, actor int, method, p string, status int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, p, strings.NewReader("")).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s %s got %d want %d: %s", method, p, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	call := func(actor int, method, p string, status int) []byte {
		t.Helper()
		return callWithT(t, actor, method, p, status)
	}
	type item struct {
		ID                   int64
		Source, FriendStatus string
		MutualFriendsCount   *int64
		ReadAt               *time.Time
		PostID, SenderID     int64
	}
	type page struct {
		Items        []item
		NextCursor   *string
		UnreadCounts map[string]int64
	}
	list := func(actor int, q string) page {
		t.Helper()
		var v page
		if e = json.Unmarshal(call(actor, "GET", path+q, 200), &v); e != nil {
			t.Fatal(e)
		}
		return v
	}
	first := list(0, "?limit=1")
	if len(first.Items) != 1 || first.Items[0].Source != "friend" || first.Items[0].ID != notice || first.Items[0].FriendStatus != "pending" || first.Items[0].MutualFriendsCount == nil || *first.Items[0].MutualFriendsCount != 1 || first.NextCursor == nil || first.UnreadCounts["all"] != 3 || first.UnreadCounts["friends"] != 1 || first.UnreadCounts["travel"] != 1 {
		t.Fatal(first)
	}
	// A newer event must not shift page boundaries; it has a different source and ID.
	exec("INSERT INTO friend_request_events(sender_id,recipient_id,created_at) VALUES($1,$2,NOW()+INTERVAL '1 minute')", ids[3], ids[0])
	next := list(0, "?limit=10&cursor="+*first.NextCursor)
	if len(next.Items) != 2 || next.Items[0].Source != "mention" || next.Items[0].ID != notice || next.Items[0].PostID != post || next.Items[1].Source != "travel" {
		t.Fatal(next)
	}
	read := fmt.Sprintf("%s/friend/%d/read", path, notice)
	call(3, "POST", read, 404)
	call(0, "POST", read, 204)
	unread := list(0, "?filter=unread")
	if unread.UnreadCounts["all"] != 3 || unread.UnreadCounts["friends"] != 1 || len(unread.Items) != 3 {
		t.Fatal(unread)
	}
	call(0, "POST", path+"/read-all?filter=friends", 204)
	if v := list(0, "?filter=friends"); len(v.Items) != 2 || v.UnreadCounts["all"] != 2 || v.UnreadCounts["friends"] != 0 {
		t.Fatal(v)
	}
	call(0, "POST", path+"/read-all?filter=travel", 204)
	if v := list(0, "?filter=travel"); len(v.Items) != 1 || v.UnreadCounts["travel"] != 0 || v.UnreadCounts["all"] != 1 {
		t.Fatal(v)
	}
	// A processed invitation must no longer be actionable.
	exec("UPDATE friend_connections SET status='accepted' WHERE user_low=$1 AND user_high=$2", ids[0], ids[1])
	if v := list(0, "?filter=friends"); v.Items[1].FriendStatus != "accepted" {
		t.Fatal(v)
	}
	exec("DELETE FROM posts WHERE id=$1", post)
	if v := list(0, ""); v.UnreadCounts["all"] != 0 || len(v.Items) != 3 {
		t.Fatal(v)
	}
	for _, pair := range [][2]int64{{ids[0], ids[1]}, {ids[1], ids[0]}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
		if v := list(0, ""); len(v.Items) != 1 || v.Items[0].SenderID != ids[3] {
			t.Fatal(v)
		}
		call(0, "POST", read, 404)
		exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1])
	}
	if v := list(1, ""); len(v.Items) != 0 {
		t.Fatal("cross-account leak", v)
	}
	call(0, "GET", path+"?cursor=bad", 400)
	call(0, "GET", path+"?limit=101", 400)
	call(0, "GET", path+"?filter=wrong", 400)
	call(0, "GET", "/api/feed/mentions", 200)
	// Reuse the now-read friend/travel fixtures and add all nine notification
	// sources, plus inaccessible and other-account rows. Device 4 is a second
	// cached session of the same recipient.
	type rowKey struct {
		source string
		id     int64
	}
	type rowState struct{ read, body string }
	targets := map[rowKey]bool{}
	insertID := func(q string, args ...any) int64 {
		t.Helper()
		var id int64
		if err := db.QueryRow(ctx, q, args...).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	add := func(source, q string, args ...any) int64 {
		t.Helper()
		n := insertID(q, args...)
		targets[rowKey{source, n}] = true
		return n
	}
	sourcePost := insertID("INSERT INTO posts(user_id,content,visibility) VALUES($1,'center recovery mention','public') RETURNING id", ids[1])
	// The previous mention was deleted; deliberately reuse its numeric ID
	// while the existing friend event with the same ID remains read.
	add("mention", "INSERT INTO post_mentions(id,post_id,user_id) VALUES($1,$2,$3) RETURNING id", notice, sourcePost, ids[0])
	ownerPost := insertID("INSERT INTO posts(user_id,content,visibility) VALUES($1,'center recovery activity','public') RETURNING id", ids[0])
	add("activity", "INSERT INTO activity_notifications(post_id,user_id,actor_id,kind,event_id) VALUES($1,$2,$3,'reaction',$1) RETURNING id", ownerPost, ids[0], ids[1])
	exec("INSERT INTO user_follows(follower_id,followed_id) VALUES($1,$2)", ids[1], ids[0])
	add("follow", "INSERT INTO user_follow_notifications(user_id,actor_id) VALUES($1,$2) RETURNING id", ids[0], ids[1])
	event := insertID("INSERT INTO social_events(creator_id,title,starts_at,visibility) VALUES($1,'fixture event',NOW()+interval '1 day','public') RETURNING id", ids[1])
	exec("INSERT INTO social_event_rsvps(event_id,user_id,status) VALUES($1,$2,'going')", event, ids[0])
	add("event", "INSERT INTO social_event_notifications(event_id,user_id,kind) VALUES($1,$2,'event_changed') RETURNING id", event, ids[0])
	nextTrip := uuid.NewString()
	exec("INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2::uuid,'fixture new trip','fixture','2026-12-24','2026-12-25')", ids[1], nextTrip)
	exec("INSERT INTO travel_trip_members(user_id,trip_id,member_id) VALUES($1,$2::uuid,$3)", ids[1], nextTrip, ids[0])
	add("travel", "INSERT INTO travel_notifications(trip_owner_id,trip_id,user_id,actor_id,kind) VALUES($1,$2::uuid,$3,$1,'travel_invite') RETURNING id", ids[1], nextTrip, ids[0])
	product := insertID("INSERT INTO market_products(seller_id,title,price_amount,price_unit,stock,status) VALUES($1,'fixture item',150,'VND',2,'published') RETURNING id", ids[0])
	order := insertID("INSERT INTO market_orders(buyer_id,seller_id,idempotency_key,amount_total,price_unit,status) VALUES($1,$2,'center-recovery-fixture',150,'VND','pending_confirmation') RETURNING id", ids[1], ids[0])
	defer func() {
		c, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		if _, err := db.Exec(c, "DELETE FROM market_orders WHERE id=$1 AND seller_id=$2", order, ids[0]); err != nil {
			t.Error(err)
		}
	}()
	exec("INSERT INTO market_order_items(order_id,product_id,title,unit_price,quantity) VALUES($1,$2,'fixture item',150,1)", order, product)
	exec("INSERT INTO market_order_history(order_id,status,actor_role) VALUES($1,'pending_confirmation','buyer')", order)
	orderNotice := add("order", "INSERT INTO market_order_notifications(order_id,recipient_role,actor_role,status) VALUES($1,'seller','buyer','pending_confirmation') RETURNING id", order)
	version := insertID("INSERT INTO trusted_contacts(owner_id,contact_id,friend_low,friend_high,status,requested_safety,requested_location,receive_safety,accepted_at) VALUES($1,$2,LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),'accepted',true,false,true,NOW()) RETURNING version", ids[1], ids[0])
	alert := insertID("INSERT INTO safety_alerts(sender_id,client_id,fingerprint,kind) VALUES($1,'center-fixture',repeat('a',64),'safe') RETURNING id", ids[1])
	add("safety", "INSERT INTO safety_alert_recipients(alert_id,user_id,trusted_version,location_granted,push_status) VALUES($1,$2,$3,false,'skipped') RETURNING id", alert, ids[0], version)
	removed := insertID("INSERT INTO posts(user_id,content,visibility,moderation_removed_at) VALUES($1,'center removed fixture','public',NOW()) RETURNING id", ids[0])
	add("moderation", "INSERT INTO moderation_decisions(target_type,target_id,author_id,reason) VALUES('post',$1,$2,'fixture decision') RETURNING id", removed, ids[0])
	add("friend", "INSERT INTO friend_request_events(sender_id,recipient_id) VALUES($1,$2) RETURNING id", ids[1], ids[0])
	hidden := insertID("INSERT INTO friend_request_events(sender_id,recipient_id) VALUES($1,$2) RETURNING id", ids[3], ids[0])
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[0], ids[3])
	dismissedPost := insertID("INSERT INTO posts(user_id,content,visibility) VALUES($1,'dismissed fixture','public') RETURNING id", ids[1])
	dismissed := insertID("INSERT INTO post_mentions(post_id,user_id,dismissed_at) VALUES($1,$2,NOW()) RETURNING id", dismissedPost, ids[0])
	other := insertID("INSERT INTO post_mentions(post_id,user_id) VALUES($1,$2) RETURNING id", sourcePost, ids[2])
	// Fixed table names and fixture actor scopes; the order notification's
	// recipient is derived from its order, never a supplied request field.
	snapshot := func() map[rowKey]rowState {
		t.Helper()
		state := map[rowKey]rowState{}
		for _, v := range []struct{ source, query string }{
			{"mention", "SELECT id,COALESCE(read_at::text,''),(to_jsonb(n)-'read_at')::text FROM post_mentions n WHERE user_id=ANY($1::bigint[])"},
			{"activity", "SELECT id,COALESCE(read_at::text,''),(to_jsonb(n)-'read_at')::text FROM activity_notifications n WHERE user_id=ANY($1::bigint[])"},
			{"follow", "SELECT id,COALESCE(read_at::text,''),(to_jsonb(n)-'read_at')::text FROM user_follow_notifications n WHERE user_id=ANY($1::bigint[])"},
			{"event", "SELECT id,COALESCE(read_at::text,''),(to_jsonb(n)-'read_at')::text FROM social_event_notifications n WHERE user_id=ANY($1::bigint[])"},
			{"travel", "SELECT id,COALESCE(read_at::text,''),(to_jsonb(n)-'read_at')::text FROM travel_notifications n WHERE user_id=ANY($1::bigint[])"},
			{"order", "SELECT n.id,COALESCE(n.read_at::text,''),(to_jsonb(n)-'read_at')::text FROM market_order_notifications n JOIN market_orders o ON o.id=n.order_id WHERE o.buyer_id=ANY($1::bigint[]) AND o.seller_id=ANY($1::bigint[])"},
			{"safety", "SELECT id,COALESCE(read_at::text,''),(to_jsonb(n)-'read_at')::text FROM safety_alert_recipients n WHERE user_id=ANY($1::bigint[])"},
			{"moderation", "SELECT id,COALESCE(read_at::text,''),(to_jsonb(n)-'read_at')::text FROM moderation_decisions n WHERE author_id=ANY($1::bigint[])"},
			{"friend", "SELECT id,COALESCE(read_at::text,''),(to_jsonb(n)-'read_at')::text FROM friend_request_events n WHERE recipient_id=ANY($1::bigint[])"},
		} {
			rows, err := db.Query(ctx, v.query, ids[:])
			if err != nil {
				t.Fatal(err)
			}
			for rows.Next() {
				var key rowKey
				var value rowState
				key.source = v.source
				if err = rows.Scan(&key.id, &value.read, &value.body); err != nil {
					rows.Close()
					t.Fatal(err)
				}
				state[key] = value
			}
			err = rows.Err()
			rows.Close()
			if err != nil {
				t.Fatal(err)
			}
		}
		return state
	}
	before := snapshot()
	if len(targets) != 9 {
		t.Fatal("missing fixture source")
	}
	for k := range targets {
		if v, ok := before[k]; !ok || v.read != "" {
			t.Fatal("target not unread", k)
		}
	}
	for _, k := range []rowKey{{"friend", hidden}, {"mention", dismissed}, {"mention", other}} {
		if v, ok := before[k]; !ok || v.read != "" {
			t.Fatal("excluded fixture not unread", k)
		}
	}
	if before[rowKey{"friend", notice}].read == "" {
		t.Fatal("prior read collision missing")
	}
	if v := list(0, "?filter=unread"); len(v.Items) != 9 || v.UnreadCounts["all"] != 9 || v.UnreadCounts["friends"] != 1 || v.UnreadCounts["travel"] != 1 {
		t.Fatal("unread fixture mismatch", v)
	}
	projections := map[int][]byte{}
	for _, i := range []int{0, 1, 2, 3, 4} {
		projections[i] = call(i, "GET", path, 200)
	}
	if !bytes.Equal(projections[0], projections[4]) {
		t.Fatal("two devices disagree before write")
	}
	var subs [4]*redis.PubSub
	for i := range subs {
		subs[i] = rdb.Subscribe(ctx, authx.UserChannel(ids[i]))
		defer subs[i].Close()
		c, stop := context.WithTimeout(ctx, 3*time.Second)
		_, err := subs[i].Receive(c)
		stop()
		if err != nil {
			t.Fatal(err)
		}
	}
	checkSignals := func(want int) {
		t.Helper()
		for i, sub := range subs {
			c, stop := context.WithTimeout(ctx, 3*time.Second)
			marker := uuid.NewString()
			if n, err := rdb.Publish(c, authx.UserChannel(ids[i]), marker).Result(); err != nil || n < 1 {
				stop()
				t.Fatal("marker publish failed", err)
			}
			got := 0
			for {
				m, err := sub.ReceiveMessage(c)
				if err != nil {
					stop()
					t.Fatal(err)
				}
				if m.Payload == marker {
					break
				}
				if m.Payload != `{"type":"feed.notification.updated","conversationId":0}` {
					stop()
					t.Fatal("unexpected notification event")
				}
				got++
			}
			stop()
			n := 0
			if i == 0 {
				n = want
			}
			if got != n {
				t.Fatalf("actor%d events=%d want%d", i, got, n)
			}
		}
	}
	// Every source must also report an actual single-row commit failure
	// without changing an identically numbered row in another source.
	for _, source := range []struct{ name, table string }{
		{"mention", "post_mentions"}, {"activity", "activity_notifications"},
		{"follow", "user_follow_notifications"}, {"event", "social_event_notifications"},
		{"travel", "travel_notifications"}, {"order", "market_order_notifications"},
		{"safety", "safety_alert_recipients"}, {"moderation", "moderation_decisions"},
		{"friend", "friend_request_events"},
	} {
		t.Run("single read "+source.name+" commit recovery", func(t *testing.T) {
			var target int64
			for k := range targets {
				if k.source == source.name {
					target = k.id
				}
			}
			if target == 0 {
				t.Fatal("missing source fixture")
			}
			ident := pgx.Identifier{fmt.Sprintf("center_single_fault_%d", ids[0])}.Sanitize()
			create := func(q string) {
				t.Helper()
				if _, err := db.Exec(ctx, q); err != nil {
					t.Fatal(err)
				}
			}
			drop := func(q string) {
				t.Cleanup(func() {
					c, stop := context.WithTimeout(context.Background(), 5*time.Second)
					defer stop()
					if _, err := db.Exec(c, q); err != nil {
						t.Error(err)
					}
				})
			}
			create("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture single read commit fault'; END $$")
			drop("DROP FUNCTION " + ident + "()")
			create(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER UPDATE ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.id=%d AND OLD.read_at IS NULL AND NEW.read_at IS NOT NULL) EXECUTE FUNCTION %s()", ident, source.table, target, ident))
			drop("DROP TRIGGER " + ident + " ON " + source.table)
			callWithT(t, 4, "POST", fmt.Sprintf("%s/%s/%d/read", path, source.name, target), 503)
			if !maps.Equal(snapshot(), before) {
				t.Fatal("single read failure changed a durable row")
			}
			for i, v := range projections {
				if !bytes.Equal(v, callWithT(t, i, "GET", path, 200)) {
					t.Fatalf("actor/device %d changed on single read failure", i)
				}
			}
			checkSignals(0)
		})
		if t.Failed() {
			return
		}
	}
	if !t.Run("nine source read all commit failure", func(t *testing.T) {
		ident := pgx.Identifier{fmt.Sprintf("center_read_recovery_%d", ids[0])}.Sanitize()
		create := func(q string) {
			t.Helper()
			if _, err := db.Exec(ctx, q); err != nil {
				t.Fatal(err)
			}
		}
		drop := func(q string) {
			t.Cleanup(func() {
				c, stop := context.WithTimeout(context.Background(), 5*time.Second)
				defer stop()
				if _, err := db.Exec(c, q); err != nil {
					t.Error(err)
				}
			})
		}
		create("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture read-all commit fault'; END $$")
		drop("DROP FUNCTION " + ident + "()")
		create(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER UPDATE ON market_order_notifications DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.id=%d AND OLD.read_at IS NULL AND NEW.read_at IS NOT NULL) EXECUTE FUNCTION %s()", ident, orderNotice, ident))
		drop("DROP TRIGGER " + ident + " ON market_order_notifications")
		callWithT(t, 0, "POST", path+"/read-all?filter=unread", 503)
	}) {
		return
	}
	if !maps.Equal(snapshot(), before) {
		t.Fatal("read-all fault partially committed")
	}
	for i, v := range projections {
		if !bytes.Equal(v, call(i, "GET", path, 200)) {
			t.Fatalf("actor/device %d projection changed on failure", i)
		}
	}
	checkSignals(0)
	call(4, "POST", path+"/read-all?filter=unread", 204)
	checkSignals(1)
	after := snapshot()
	if len(after) != len(before) {
		t.Fatal("read-all added or removed rows")
	}
	var readStamp string
	for k, v := range before {
		got, ok := after[k]
		if !ok || got.body != v.body {
			t.Fatal("read-all changed non-read fields", k)
		}
		if targets[k] {
			if got.read == "" {
				t.Fatal("visible target not read", k)
			}
			if readStamp == "" {
				readStamp = got.read
			}
			if got.read != readStamp {
				t.Fatal("read-all timestamps differ across sources", k)
			}
		} else if got.read != v.read {
			t.Fatal("read-all changed prior or excluded notice", k)
		}
	}
	for _, a := range []int{0, 4} {
		v := list(a, "?filter=unread")
		if len(v.Items) != 0 || v.UnreadCounts["all"] != 0 || v.UnreadCounts["friends"] != 0 || v.UnreadCounts["travel"] != 0 {
			t.Fatal("device unread count not converged", a, v)
		}
	}
	for _, i := range []int{1, 2, 3} {
		if !bytes.Equal(projections[i], call(i, "GET", path, 200)) {
			t.Fatalf("other user%d changed", i)
		}
	}
	call(0, "POST", path+"/read-all?filter=all", 204)
	checkSignals(1)
	if !maps.Equal(after, snapshot()) {
		t.Fatal("read-all replay changed read timestamp")
	}
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[0], ids[3])
	v := list(4, "?filter=unread")
	if len(v.Items) != 1 || v.Items[0].ID != hidden || v.Items[0].Source != "friend" || v.UnreadCounts["all"] != 1 {
		t.Fatal("formerly blocked notification was incorrectly read", v)
	}

	// Put two fresh, visible unread rows at the same numeric ID and read them
	// separately through both devices, including the filter and owner boundaries.
	t.Run("single read collision isolation", func(t *testing.T) {
		collision := notice + 1
		exec("INSERT INTO friend_request_events(id,sender_id,recipient_id) VALUES($1,$2,$3)", collision, ids[1], ids[0])
		p := insertID("INSERT INTO posts(user_id,content,visibility) VALUES($1,'single read collision fixture','public') RETURNING id", ids[1])
		exec("INSERT INTO post_mentions(id,post_id,user_id) VALUES($1,$2,$3)", collision, p, ids[0])
		friendKey, mentionKey := rowKey{"friend", collision}, rowKey{"mention", collision}
		friendPath := fmt.Sprintf("%s/friend/%d/read", path, collision)
		mentionPath := fmt.Sprintf("%s/mention/%d/read", path, collision)
		base := snapshot()
		if base[friendKey].read != "" || base[mentionKey].read != "" {
			t.Fatal("collision was not unread")
		}
		callWithT(t, 3, "POST", mentionPath, 404)
		callWithT(t, 4, "POST", mentionPath+"?filter=friends", 404)
		if !maps.Equal(base, snapshot()) {
			t.Fatal("denied single read modified a row")
		}
		checkSignals(0)
		assertSingle := func(previous map[rowKey]rowState, key rowKey) map[rowKey]rowState {
			t.Helper()
			got := snapshot()
			if len(got) != len(previous) {
				t.Fatal("single read changed row count")
			}
			for k, old := range previous {
				now, ok := got[k]
				if !ok || now.body != old.body {
					t.Fatal("single read changed non-read fields", k)
				}
				if k == key {
					if old.read != "" || now.read == "" {
						t.Fatal("single read failed to set timestamp", k)
					}
				} else if now.read != old.read {
					t.Fatal("single read changed a different row", k)
				}
			}
			return got
		}
		callWithT(t, 4, "POST", mentionPath+"?filter=unread", 204)
		checkSignals(1)
		current := assertSingle(base, mentionKey)
		callWithT(t, 0, "POST", mentionPath, 204)
		checkSignals(1)
		if !maps.Equal(current, snapshot()) {
			t.Fatal("single read replay changed timestamp")
		}
		callWithT(t, 0, "POST", friendPath+"?filter=friends", 204)
		checkSignals(1)
		current = assertSingle(current, friendKey)
		for _, actor := range []int{0, 4} {
			page := list(actor, "?filter=unread")
			if len(page.Items) != 1 || page.Items[0].ID != hidden || page.Items[0].Source != "friend" || page.UnreadCounts["all"] != 1 {
				t.Fatalf("device %d has wrong residual unread set", actor)
			}
		}
		if err := database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
		if !maps.Equal(current, snapshot()) {
			t.Fatal("migration replay changed single read state")
		}
		checkSignals(0)
	})
	if t.Failed() {
		return
	}

	// Exercise the legacy client's read/unread/hide endpoints against exactly
	// the same durable rows and modern center projections, without another fixture.
	t.Run("legacy notification lifecycle recovery", func(t *testing.T) {
		const legacy = "/api/feed/mentions"
		var activity, moderation rowKey
		for k := range targets {
			switch k.source {
			case "activity":
				activity = k
			case "moderation":
				moderation = k
			}
		}
		if activity.id == 0 || moderation.id == 0 {
			t.Fatal("missing legacy fixture")
		}
		legacyPath := func(id int64, action string) string { return fmt.Sprintf("%s/%d/%s", legacy, id, action) }
		project := func() map[string][]byte {
			t.Helper()
			p := map[string][]byte{}
			for _, a := range []int{0, 1, 2, 3, 4} {
				p[fmt.Sprintf("center-%d", a)] = callWithT(t, a, "GET", path, 200)
				p[fmt.Sprintf("legacy-%d", a)] = callWithT(t, a, "GET", legacy, 200)
			}
			return p
		}
		checkProjected := func(prior map[string][]byte) {
			t.Helper()
			for k, v := range project() {
				if !bytes.Equal(v, prior[k]) {
					t.Fatalf("legacy failed write changed projection %s", k)
				}
			}
		}
		fault := func(table, predicate, request string) {
			t.Helper()
			before, prior := snapshot(), project()
			ident := pgx.Identifier{fmt.Sprintf("center_legacy_fault_%d", ids[0])}.Sanitize()
			exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture legacy notice commit fault'; END $$")
			defer exec("DROP FUNCTION " + ident + "()")
			exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER UPDATE ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", ident, table, predicate, ident))
			defer exec("DROP TRIGGER " + ident + " ON " + table)
			callWithT(t, 0, "POST", request, 500)
			if !maps.Equal(before, snapshot()) {
				t.Fatal("legacy failed mutation changed durable notification rows")
			}
			checkProjected(prior)
			checkSignals(0)
		}
		fault("activity_notifications", fmt.Sprintf("NEW.id=%d AND OLD.read_at IS NOT NULL AND NEW.read_at IS NULL", activity.id), legacyPath(activity.id, "unread"))
		// Use a sequence-generated legacy mention. The deliberately huge
		// collision ID above belongs to the source-qualified modern contract.
		legacyTargets := maps.Clone(targets)
		delete(legacyTargets, rowKey{"mention", notice})
		legacyPost := insertID("INSERT INTO posts(user_id,content,visibility) VALUES($1,'legacy lifecycle fixture','public') RETURNING id", ids[1])
		legacyMention := insertID("INSERT INTO post_mentions(post_id,user_id,read_at) VALUES($1,$2,NOW()) RETURNING id", legacyPost, ids[0])
		legacyTargets[rowKey{"mention", legacyMention}] = true
		// Unread each of the eight legacy sources; friend events and all
		// other notifications must stay unchanged.
		initial := snapshot()
		for k := range legacyTargets {
			if k.source == "friend" {
				continue
			}
			callWithT(t, 4, "POST", legacyPath(k.id, "unread"), 204)
			checkSignals(1)
		}
		unread := snapshot()
		for k, old := range initial {
			now, ok := unread[k]
			if !ok || now.body != old.body {
				t.Fatal("legacy unread changed non-read fields", k)
			}
			if legacyTargets[k] && k.source != "friend" {
				if old.read == "" || now.read != "" {
					t.Fatal("legacy unread did not clear target", k)
				}
			} else if old.read != now.read {
				t.Fatal("legacy unread changed unrelated row", k)
			}
		}
		for _, a := range []int{0, 4} {
			if p := list(a, "?filter=unread"); len(p.Items) != 9 || p.UnreadCounts["all"] != 9 || p.UnreadCounts["friends"] != 1 {
				t.Fatal("modern projection disagrees with legacy writes", a)
			}
		}
		fault("moderation_decisions", fmt.Sprintf("NEW.id=%d AND OLD.read_at IS NULL AND NEW.read_at IS NOT NULL", moderation.id), legacy+"/read-all")
		callWithT(t, 4, "POST", legacy+"/read-all", 204)
		checkSignals(1)
		marked := snapshot()
		var stamp string
		for k, old := range unread {
			now, ok := marked[k]
			if !ok || now.body != old.body {
				t.Fatal("legacy bulk read changed non-read fields", k)
			}
			if legacyTargets[k] && k.source != "friend" {
				if now.read == "" {
					t.Fatal("legacy bulk read missed target", k)
				}
				if stamp == "" {
					stamp = now.read
				}
				if stamp != now.read {
					t.Fatal("legacy read-all timestamps differ")
				}
			} else if now.read != old.read {
				t.Fatal("legacy read-all touched unrelated row", k)
			}
		}
		for _, a := range []int{0, 4} {
			if p := list(a, "?filter=unread"); len(p.Items) != 1 || p.Items[0].ID != hidden || p.Items[0].Source != "friend" {
				t.Fatal("legacy read-all touched friend inbox", a)
			}
		}
		fault("activity_notifications", fmt.Sprintf("NEW.id=%d AND OLD.dismissed_at IS NULL AND NEW.dismissed_at IS NOT NULL", activity.id), legacyPath(activity.id, "hide"))
		callWithT(t, 3, "POST", legacyPath(activity.id, "hide"), 404)
		checkSignals(0)
		if !maps.Equal(marked, snapshot()) {
			t.Fatal("foreign hide changed notification rows")
		}
		callWithT(t, 4, "POST", legacyPath(activity.id, "hide"), 204)
		checkSignals(1)
		dismissedState := snapshot()
		for k, old := range marked {
			now, ok := dismissedState[k]
			if !ok || now.read != old.read {
				t.Fatal("hide changed read timestamp or deleted row", k)
			}
			if k != activity {
				if now.body != old.body {
					t.Fatal("hide changed non-target row", k)
				}
				continue
			}
			var beforeFields, afterFields map[string]json.RawMessage
			if json.Unmarshal([]byte(old.body), &beforeFields) != nil || json.Unmarshal([]byte(now.body), &afterFields) != nil ||
				string(beforeFields["dismissed_at"]) != "null" || string(afterFields["dismissed_at"]) == "null" {
				t.Fatal("hide did not persist dismissal")
			}
			delete(beforeFields, "dismissed_at")
			delete(afterFields, "dismissed_at")
			beforeJSON, _ := json.Marshal(beforeFields)
			afterJSON, _ := json.Marshal(afterFields)
			if !bytes.Equal(beforeJSON, afterJSON) {
				t.Fatal("hide changed other target fields")
			}
		}
		for _, a := range []int{0, 4} {
			for _, item := range list(a, "?filter=all").Items {
				if item.Source == activity.source && item.ID == activity.id {
					t.Fatal("hidden activity remained visible in modern center")
				}
			}
			var items []postMention
			if err := json.Unmarshal(callWithT(t, a, "GET", legacy, 200), &items); err != nil {
				t.Fatal(err)
			}
			for _, item := range items {
				if item.ID == activity.id {
					t.Fatal("hidden activity remained visible in legacy inbox")
				}
			}
		}
		callWithT(t, 0, "POST", legacyPath(activity.id, "unread"), 404)
		callWithT(t, 4, "POST", fmt.Sprintf("%s/activity/%d/read", path, activity.id), 404)
		checkSignals(0)
		if err := database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
		if !maps.Equal(dismissedState, snapshot()) {
			t.Fatal("dismissal replay or migration changed durable state")
		}
	})
}

func TestNotificationCursorRoundTrip(t *testing.T) {
	v := notificationCursor{CreatedAt: time.Now().UTC(), Source: "friend", ID: 42}
	got, e := decodeNotificationCursor(encodeNotificationCursor(v))
	if e != nil || got != v {
		t.Fatal(got, e)
	}
	for _, v := range []notificationCursor{{Source: "friend", ID: 42}, {CreatedAt: time.Now(), Source: "unknown", ID: 42}, {CreatedAt: time.Now(), Source: "friend", ID: 0}} {
		if _, e = decodeNotificationCursor(encodeNotificationCursor(v)); e == nil {
			t.Fatal("accepted invalid cursor", v)
		}
	}
}
