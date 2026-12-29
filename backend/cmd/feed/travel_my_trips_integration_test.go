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

func TestMyTravelTripsIntegration(t *testing.T) {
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
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	var ids [4]int64
	var names, tokens, sessions [4]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	const secret = "my-trips-fixture"
	for i := range ids {
		names[i] = fmt.Sprintf("mt_%s_%d", uuid.NewString(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		sessions[i] = sid
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", names[i], ids[i], sid)
		tokens[i], err = authx.Sign(secret, ids[i], names[i], names[i], sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	firstBucket := time.Now().Unix() / 60
	keys := func(end int64) []string {
		var owned []string
		for i, uid := range ids {
			owned = append(owned, fmt.Sprintf("chatnet:auth:session:active:%d:%s", uid, sessions[i]))
			for bucket := firstBucket; bucket <= end; bucket++ {
				for _, scope := range []string{"travel-invite-write", "travel-invites", "travel-member-write", "travel-trips-list", "travel-trip"} {
					owned = append(owned, fmt.Sprintf("chatnet:rate:feed:%s:%d:%d", scope, bucket, uid))
				}
			}
		}
		return owned
	}
	if n, err := rdb.Exists(ctx, keys(firstBucket)...).Result(); err != nil || n != 0 {
		t.Fatal("my trips fixture keys occupied", err)
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		owned := keys(time.Now().Unix() / 60)
		if err := rdb.Del(cleanup, owned...).Err(); err != nil {
			t.Error("my trips fixture cleanup", err)
			return
		}
		if n, err := rdb.Exists(cleanup, owned...).Result(); err != nil || n != 0 {
			t.Error("my trips fixture keys remain", err)
		}
	}()
	today := time.Now().UTC()
	day := func(offset int) string { return today.AddDate(0, 0, offset).Format("2006-01-02") }
	insert := func(owner int, id, start, end string) {
		exec("INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2::uuid,'Fixture','Fixture',$3::date,$4::date)", ids[owner], id, start, end)
	}
	past, current, upcoming, missing, duplicate := uuid.NewString(), uuid.NewString(), uuid.NewString(), uuid.NewString(), uuid.NewString()
	insert(1, past, day(-9), day(-5))
	insert(1, current, day(-1), day(1))
	insert(1, upcoming, day(4), day(7))
	// Production schema rejects actual NULL. Legacy nonfinite date is a safe defensive fixture.
	if _, err = db.Exec(ctx, "INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2::uuid,'Fixture','Fixture',NULL,NULL)", ids[1], missing); err == nil {
		t.Fatal("schema unexpectedly accepts missing dates")
	}
	insert(1, missing, "-infinity", "-infinity")
	insert(0, duplicate, day(4), day(7))
	insert(2, duplicate, day(4), day(8))
	exec("INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted,can_edit_stages) VALUES($1,$2::uuid,$3,FALSE,FALSE),($1,$2::uuid,$4,TRUE,FALSE),($5,$2::uuid,$3,TRUE,TRUE)", ids[0], duplicate, ids[1], ids[3], ids[2])
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.mountTravelPassport(mux)
	req := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s %s got %d want %d %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	const base = "/api/feed/travel/me/trips"
	type page struct {
		Trips      []myTravelTrip
		NextCursor *string
	}
	list := func(path string) page {
		t.Helper()
		var p page
		if err := json.Unmarshal(req(1, "GET", path, "", 200), &p); err != nil {
			t.Fatal(err)
		}
		return p
	}
	find := func(p page, owner int, id string) *myTravelTrip {
		for i := range p.Trips {
			if p.Trips[i].OwnerID == ids[owner] && p.Trips[i].ID == id {
				return &p.Trips[i]
			}
		}
		return nil
	}
	p := list(base)
	if len(p.Trips) != 5 || find(p, 0, duplicate) != nil {
		t.Fatal("pending invitation in list", p)
	}
	for id, group := range map[string]string{past: "past", current: "current", upcoming: "upcoming", missing: "undated"} {
		v := find(p, 1, id)
		if v == nil || v.TimeGroup != group || !v.IsOwner || !v.CanEdit || v.MemberCount != 1 {
			t.Fatal("wrong own trip", id, v)
		}
		if group == "undated" && (v.StartDate != nil || v.EndDate != nil) {
			t.Fatal("invalid date leaked", v)
		}
	}
	if v := find(p, 2, duplicate); v == nil || v.IsOwner || !v.CanEdit || v.OwnerUsername != names[2] || v.MemberCount != 2 {
		t.Fatal("accepted editor missing")
	}
	var invites []travelInvitation
	if err = json.Unmarshal(req(1, "GET", "/api/feed/travel/me/invitations", "", 200), &invites); err != nil {
		t.Fatal(err)
	}
	pending := false
	for _, v := range invites {
		if v.Owner == names[0] && v.ID == duplicate && !v.Accepted {
			pending = true
		}
	}
	if !pending {
		t.Fatal("pending invitation lost")
	}
	req(1, "PUT", "/api/feed/travel/me/invitations/"+names[0]+"/"+duplicate, "", 204)
	p = list(base)
	if v := find(p, 0, duplicate); v == nil || v.IsOwner || v.CanEdit || v.MemberCount != 3 || v.OwnerDisplayName != names[0] {
		t.Fatal("accepted trip/count missing", v)
	}
	// Same start date and UUID across owners must remain distinct across cursor pages.
	seen := map[string]bool{}
	path := base + "?limit=1"
	for n := 0; n < 7; n++ {
		page := list(path)
		if len(page.Trips) != 1 {
			t.Fatal("bad page", page)
		}
		item := page.Trips[0]
		key := fmt.Sprintf("%d/%s", item.OwnerID, item.ID)
		if seen[key] {
			t.Fatal("duplicate page", key)
		}
		seen[key] = true
		if page.NextCursor == nil {
			break
		}
		path = base + "?limit=1&after=" + *page.NextCursor
	}
	if len(seen) != 6 {
		t.Fatal("missing page", seen)
	}
	req(1, "GET", base+"?after=bad", "", 400)
	req(1, "GET", base+"?limit=0", "", 400)
	for _, pair := range [][2]int64{{ids[1], ids[0]}, {ids[0], ids[1]}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
		if find(list(base), 0, duplicate) != nil {
			t.Fatal("blocked trip visible")
		}
		exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1])
	}
	req(0, "DELETE", fmt.Sprintf("/api/feed/travel/me/trips/%s/members/%s", duplicate, names[1]), "", 204)
	if find(list(base), 0, duplicate) != nil {
		t.Fatal("removed member sees trip")
	}
	var old struct{ Trips []travelTrip }
	if err = json.Unmarshal(req(1, "GET", "/api/feed/travel/passports/"+names[1]+"/trips", "", 200), &old); err != nil || len(old.Trips) != 4 {
		t.Fatal("legacy trip API changed", old, err)
	}
	// Both ends of a single-day trip are inclusive in UTC. Simulate the
	// calendar advancing by moving only the synthetic trip's dates.
	putCurrent := func(id, start, end string) {
		t.Helper()
		body := fmt.Sprintf(`{"title":"Fixture","destination":"Fixture","startDate":%q,"endDate":%q,"current":true,"lookingForCompanion":true}`, start, end)
		req(1, "PUT", base+"/"+id, body, 200)
	}
	putCurrent(current, day(0), day(0))
	checkDay := func(id, group, start, end string, active bool) {
		t.Helper()
		v := find(list(base), 1, id)
		if v == nil || v.TimeGroup != group || v.Current != active || v.LookingForCompanion != active ||
			v.StartDate == nil || *v.StartDate != start || v.EndDate == nil || *v.EndDate != end || v.MemberCount != 1 {
			t.Fatal("day boundary or current-trip projection mismatch", id, v)
		}
	}
	checkDay(current, "current", day(0), day(0), true)
	exec("UPDATE travel_trips SET start_date=$3::date,end_date=$3::date WHERE user_id=$1 AND id=$2::uuid", ids[1], current, day(-1))
	checkDay(current, "past", day(-1), day(-1), false)
	putCurrent(upcoming, day(0), day(0))
	checkDay(upcoming, "current", day(0), day(0), true)
	checkDay(current, "past", day(-1), day(-1), false)
	var retired, retiredCompanion bool
	if err := db.QueryRow(ctx, "SELECT current_trip,looking_for_companion FROM travel_trips WHERE user_id=$1 AND id=$2::uuid", ids[1], current).Scan(&retired, &retiredCompanion); err != nil || retired || retiredCompanion {
		t.Fatal("expired current trip was not retired atomically", err)
	}
	snapshot := func() string {
		t.Helper()
		var raw string
		if err := db.QueryRow(ctx, "SELECT jsonb_agg(to_jsonb(t) ORDER BY user_id,id)::text FROM travel_trips t WHERE user_id=ANY($1::bigint[])", ids[:]).Scan(&raw); err != nil {
			t.Fatal(err)
		}
		return raw
	}
	before := snapshot()
	beforeList := string(req(1, "GET", base, "", 200))
	for i := 0; i < 2; i++ {
		if err := database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
	}
	if snapshot() != before || string(req(1, "GET", base, "", 200)) != beforeList {
		t.Fatal("migration changed the retired or new current trip")
	}
}
