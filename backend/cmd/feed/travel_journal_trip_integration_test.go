package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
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

func TestTravelJournalTripIntegration(t *testing.T) {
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
	for range 2 {
		if err = database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	var ids [4]int64
	var names, tokens [4]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	const secret = "journal-trip-fixture"
	for i := range ids {
		names[i] = fmt.Sprintf("jn_%s_%d", uuid.NewString(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", names[i], ids[i], sid)
		tokens[i], err = authx.Sign(secret, ids[i], names[i], names[i], sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	trip, other := uuid.NewString(), uuid.NewString()
	for _, id := range []string{trip, other} {
		exec("INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2::uuid,'Fixture','Fixture','2026-12-24','2026-12-27')", ids[0], id)
	}
	exec("INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) VALUES($1,$2::uuid,$3,TRUE),($1,$2::uuid,$4,FALSE),($1,$2::uuid,$5,TRUE)", ids[0], trip, ids[1], ids[2], ids[3])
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
			t.Fatalf("%s %s actor %d: %d want %d %s", method, path, actor, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	base := "/api/feed/travel/me/journal/"
	journal := func(author int) string { return "/api/feed/travel/passports/" + names[author] + "/journal" }
	filter := func(author int, id string) string {
		return journal(author) + "?tripId=" + id + fmt.Sprintf("&tripOwnerId=%d", ids[0])
	}
	type page struct {
		Notes      []travelNote
		NextCursor *string
	}
	read := func(actor int, path string) page {
		t.Helper()
		var p page
		if err := json.Unmarshal(req(actor, "GET", path, "", 200), &p); err != nil {
			t.Fatal(err)
		}
		return p
	}
	note := func(actor int, path, id string) travelNote {
		t.Helper()
		for _, v := range read(actor, path).Notes {
			if v.ID == id {
				return v
			}
		}
		t.Fatal("note missing", id)
		return travelNote{}
	}
	link := func(content, id string, shared bool) string {
		return fmt.Sprintf(`{"day":"2026-12-24","note":%q,"title":"Fixture title","tripId":%q,"tripOwnerId":%d,"shared":%t}`, content, id, ids[0], shared)
	}
	legacy, ownPrivate, ownShared, memberShared, otherNote := uuid.NewString(), uuid.NewString(), uuid.NewString(), uuid.NewString(), uuid.NewString()
	req(2, "PUT", base+uuid.NewString(), link("Not allowed", trip, true), 404)
	req(0, "PUT", base+legacy, `{"day":"2026-12-24","note":"Legacy public","shared":true}`, 204)
	req(0, "PUT", base+ownPrivate+"?version=new", link("Private", trip, false), 204)
	req(0, "PUT", base+ownShared+"?version=new", link("Shared", trip, true), 204)
	req(1, "PUT", base+memberShared, link("Member shared", trip, true), 204)
	req(0, "PUT", base+otherNote, link("Other trip", other, true), 204)
	if p := read(1, filter(0, trip)); len(p.Notes) != 1 || p.Notes[0].ID != ownShared {
		t.Fatal("private or other trip leaked", p)
	}
	if p := read(2, filter(0, trip)); len(p.Notes) != 0 {
		t.Fatal("pending member sees linked journal")
	}
	if p := read(2, journal(0)); len(p.Notes) != 1 || p.Notes[0].ID != legacy || p.Notes[0].TripID != nil {
		t.Fatal("legacy visibility changed", p)
	}
	if p := read(3, filter(1, trip)); len(p.Notes) != 1 || p.Notes[0].ID != memberShared {
		t.Fatal("member shared note unavailable")
	}
	v := note(0, filter(0, trip), ownPrivate)
	if v.Title == nil || *v.Title != "Fixture title" || v.TripID == nil || *v.TripID != trip {
		t.Fatal(v)
	}
	req(0, "PUT", base+ownPrivate+"?version="+url.QueryEscape(v.UpdatedAt), `{"day":"2026-12-24","note":"Legacy edit"}`, 204)
	v = note(0, filter(0, trip), ownPrivate)
	if v.Title == nil || *v.Title != "Fixture title" || v.TripID == nil || *v.TripID != trip || v.Note != "Legacy edit" {
		t.Fatal("omitted metadata lost", v)
	}
	req(0, "PUT", base+ownPrivate, `{"day":"2026-12-24","note":"Legacy versionless"}`, 204)
	v = note(0, filter(0, trip), ownPrivate)
	if v.Title == nil || v.TripID == nil {
		t.Fatal("versionless omission lost", v)
	}
	for _, pair := range [][2]int64{{ids[0], ids[3]}, {ids[3], ids[0]}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
		if len(read(3, filter(1, trip)).Notes) != 0 {
			t.Fatal("blocked trip membership leak")
		}
		exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1])
	}
	req(1, "DELETE", "/api/feed/travel/me/invitations/"+names[0]+"/"+trip, "", 204)
	if len(read(1, filter(0, trip)).Notes) != 0 || len(read(3, filter(1, trip)).Notes) != 0 {
		t.Fatal("former participant still visible")
	}
	if note(1, filter(1, trip), memberShared).TripID == nil {
		t.Fatal("own journal destroyed on leave")
	}
	// Additional synthetic notes prove filtered cursor pagination across matching entries.
	for range 51 {
		exec("INSERT INTO travel_journal_notes(user_id,id,day,note,trip_owner_id,trip_id) VALUES($1,$2::uuid,'2026-12-24','Page fixture',$1,$3::uuid)", ids[0], uuid.NewString(), trip)
	}
	first := read(0, filter(0, trip))
	if len(first.Notes) != 50 || first.NextCursor == nil {
		t.Fatal("page one", len(first.Notes))
	}
	second := read(0, filter(0, trip)+"&after="+*first.NextCursor)
	if len(second.Notes) != 3 || second.NextCursor != nil || second.Notes[0].ID <= first.Notes[49].ID {
		t.Fatal("page two", len(second.Notes))
	}
	req(0, "DELETE", "/api/feed/travel/me/trips/"+trip, "", 204)
	if len(read(0, filter(0, trip)).Notes) != 0 {
		t.Fatal("deleted trip still linked")
	}
	var title *string
	var linkID *string
	var linkOwner *int64
	var shared bool
	if err = db.QueryRow(ctx, "SELECT title,trip_id::text,trip_owner_id,shared FROM travel_journal_notes WHERE user_id=$1 AND id=$2::uuid", ids[0], ownShared).Scan(&title, &linkID, &linkOwner, &shared); err != nil || title == nil || linkID != nil || linkOwner != nil || shared {
		t.Fatal("detach privacy", err, title, linkID, shared)
	}
	if p := read(2, journal(0)); len(p.Notes) != 1 || p.Notes[0].ID != legacy {
		t.Fatal("detached note exposed", p)
	}
}
