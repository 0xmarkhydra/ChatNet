package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/database"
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
	"testing"
	"time"
)

func TestTravelStageVersioningIntegration(t *testing.T) {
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
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal("repeat migration", err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	const secret = "stage-version-fixture"
	var ids [3]int64
	var names, tokens [3]string
	for i := range ids {
		names[i] = fmt.Sprintf("stage_version_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", names[i]+"-fixture", ids[i], sid)
		tokens[i], err = authx.Sign(secret, ids[i], names[i], names[i], sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	trip := uuid.NewString()
	exec("INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2::uuid,'stage fixture','fixture','2026-12-24','2026-12-27')", ids[0], trip)
	defer db.Exec(context.Background(), "DELETE FROM travel_trips WHERE user_id=$1 AND id=$2::uuid", ids[0], trip)
	exec("INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) VALUES($1,$2::uuid,$3,TRUE),($1,$2::uuid,$4,FALSE)", ids[0], trip, ids[1], ids[2])
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.mountTravelPassport(mux)
	req := func(actor int, method, path, body string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	call := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		w := req(actor, method, path, body)
		if w.Code != status {
			t.Fatalf("%s %s actor %d: %d want %d: %s", method, path, actor, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	owner := "/api/feed/travel/me/trips/" + trip
	shared := "/api/feed/travel/shared/" + names[0] + "/" + trip + "/stages"
	own := owner + "/stages"
	grant := owner + "/members/" + names[1] + "/editor"
	item := uuid.NewString()
	legacy := `{"day":"2026-12-24","note":"original"}`
	call(0, "PUT", own+"/"+item, legacy, 204)
	call(0, "PUT", own+"/"+item, legacy, 204)
	list := func(actor int, path string) []travelStage {
		t.Helper()
		var v struct {
			Stages []travelStage `json:"stages"`
		}
		if e := json.Unmarshal(call(actor, "GET", path, "", 200), &v); e != nil {
			t.Fatal(e)
		}
		return v.Stages
	}
	if v := list(0, own); len(v) != 1 || v[0].Version != 1 {
		t.Fatal("legacy replay changed version", v)
	}
	edit := func(note string, v int64) string {
		return fmt.Sprintf(`{"day":"2026-12-24","note":%q,"version":%d}`, note, v)
	}
	call(1, "PUT", shared+"/"+item, edit("denied", 1), 403)
	call(2, "GET", "/api/feed/travel/shared/"+names[0]+"/"+trip+"/stages", "", 404)
	call(0, "PUT", grant, `{"canEdit":true}`, 200)
	if v := list(1, shared); len(v) != 1 || v[0].Version != 1 {
		t.Fatal("shared stage missing")
	}
	sub := rdb.Subscribe(ctx, authx.UserChannel(ids[1]))
	defer sub.Close()
	if _, err = sub.Receive(ctx); err != nil {
		t.Fatal(err)
	}
	events := sub.Channel()
	type result struct {
		who int
		w   *httptest.ResponseRecorder
	}
	race := func(method0, path0, body0, method1, path1, body1 string) (result, result) {
		t.Helper()
		ready := make(chan struct{})
		out := make(chan result, 2)
		go func() { <-ready; out <- result{0, req(0, method0, path0, body0)} }()
		go func() { <-ready; out <- result{1, req(1, method1, path1, body1)} }()
		close(ready)
		a, b := <-out, <-out
		if a.w.Code == 409 {
			a, b = b, a
		}
		if a.w.Code != 204 || b.w.Code != 409 {
			t.Fatalf("race %d %d %s %s", a.w.Code, b.w.Code, a.w.Body.String(), b.w.Body.String())
		}
		return a, b
	}
	latest := func(raw []byte) travelStage {
		t.Helper()
		var v struct {
			Latest travelStage `json:"latest"`
		}
		if e := json.Unmarshal(raw, &v); e != nil {
			t.Fatal(e)
		}
		if v.Latest.UpdatedAt == nil || v.Latest.UpdatedBy == nil {
			t.Fatal("missing editor/time")
		}
		return v.Latest
	}
	winner, loser := race("PUT", own+"/"+item, edit("owner wins", 1), "PUT", shared+"/"+item, edit("editor wins", 1))
	v := latest(loser.w.Body.Bytes())
	if v.Version != 2 || *v.UpdatedBy != ids[winner.who] || v.Note == "" {
		t.Fatalf("wrong conflict %+v", v)
	}
	select {
	case m := <-events:
		if !strings.Contains(m.Payload, "travel.updated") {
			t.Fatal("missing stage invalidation")
		}
	case <-time.After(2 * time.Second):
		t.Fatal("missing stage update")
	}
	call(0, "DELETE", own+"/"+item, "", 409)
	winner, loser = race("PUT", own+"/"+item, edit("new owner edit", 2), "DELETE", shared+"/"+item+"?version=2", "")
	v = latest(loser.w.Body.Bytes())
	if v.Version != 3 || *v.UpdatedBy != ids[winner.who] {
		t.Fatal("wrong delete/edit conflict")
	}
	if !v.Deleted {
		call(0, "DELETE", own+"/"+item+"?version=3", "", 204)
	}
	v = latest(call(0, "PUT", own+"/"+item, edit("stale", 2), 409))
	if !v.Deleted || v.Note != "" {
		t.Fatal("deleted stage resurrected or data leaked")
	}
	a, b := uuid.NewString(), uuid.NewString()
	call(0, "PUT", own+"/"+a, legacy, 204)
	call(0, "PUT", own+"/"+b, legacy, 204)
	order := fmt.Sprintf(`{"items":[{"id":%q,"version":1,"position":2},{"id":%q,"version":1,"position":1}]}`, a, b)
	call(1, "PUT", shared+"/order", order, 204)
	call(1, "PUT", shared+"/order", order, 409)
	if v := list(0, own); len(v) != 2 || v[0].ID != b || v[1].ID != a || v[0].Version != 2 || v[1].Version != 2 {
		t.Fatalf("wrong order %+v", v)
	}
	c := uuid.NewString()
	call(0, "PUT", own+"/"+c, legacy, 204)
	call(0, "DELETE", own+"/"+c, "", 204)
	if !latest(call(0, "PUT", own+"/"+c, legacy, 409)).Deleted {
		t.Fatal("legacy retry resurrected stage")
	}
	call(0, "PUT", grant, `{"canEdit":false}`, 200)
	call(1, "PUT", shared+"/"+a, edit("denied", 2), 403)
}
