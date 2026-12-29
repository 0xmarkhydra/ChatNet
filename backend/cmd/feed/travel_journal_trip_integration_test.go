package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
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

func TestTravelJournalTripIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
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
	var names [4]string
	var tokens [5]string
	var sessionKeys []string
	startBucket := time.Now().Unix() / 60
	defer func() {
		clean, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		for bucket := startBucket; bucket <= time.Now().Unix()/60; bucket++ {
			for _, id := range ids {
				if id == 0 {
					continue
				}
				for _, scope := range []string{"travel-notes", "travel-note-write", "travel-trip", "travel-invite-write"} {
					sessionKeys = append(sessionKeys, fmt.Sprintf("chatnet:rate:feed:%s:%d:%d", scope, bucket, id))
				}
			}
		}
		if len(sessionKeys) > 0 {
			if err := rdb.Del(clean, sessionKeys...).Err(); err != nil {
				t.Error(err)
			}
		}
	}()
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
		device := func(index int) {
			t.Helper()
			sid := uuid.NewString()
			keys := []string{fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[i], sid), fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[i], sid)}
			if n, e := rdb.Exists(ctx, keys...).Result(); e != nil || n != 0 {
				t.Fatalf("session key collision %d: %v", n, e)
			}
			sessionKeys = append(sessionKeys, keys...)
			exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", names[i]+sid, ids[i], sid)
			tokens[index], err = authx.Sign(secret, ids[i], names[i], names[i], sid)
			if err != nil {
				t.Fatal(err)
			}
		}
		device(i)
		if i == 0 {
			device(4)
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
	subs := make([]*redis.PubSub, len(ids))
	for i, id := range ids {
		subs[i] = rdb.Subscribe(ctx, authx.UserChannel(id))
		defer subs[i].Close()
		if _, e := subs[i].Receive(ctx); e != nil {
			t.Fatal(e)
		}
	}
	events := func(scope string, want ...int) {
		t.Helper()
		for i, sub := range subs {
			marker := "journal-fixture-" + uuid.NewString()
			d, done := context.WithTimeout(ctx, 3*time.Second)
			if n, e := rdb.Publish(d, authx.UserChannel(ids[i]), marker).Result(); e != nil || n != 1 {
				done()
				t.Fatalf("journal marker subscribers=%d: %v", n, e)
			}
			seen := 0
			for {
				msg, e := sub.ReceiveMessage(d)
				if e != nil {
					done()
					t.Fatal(e)
				}
				if msg.Payload == marker {
					break
				}
				var evt struct {
					Type, TravelScope string
					ConversationID    int64
				}
				if scope != "" && (json.Unmarshal([]byte(msg.Payload), &evt) != nil || evt.Type != "travel.updated" || evt.TravelScope != scope || evt.ConversationID != 0) {
					done()
					t.Fatal("unexpected journal invalidation", i)
				}
				seen++
			}
			done()
			if scope != "" {
				n := 0
				for _, actor := range want {
					if actor == i {
						n++
					}
				}
				if seen != n {
					t.Fatalf("journal actor %d received %d want %d", i, seen, n)
				}
			}
		}
	}
	snapshot := func() string {
		t.Helper()
		var out string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'trips',(SELECT jsonb_agg(to_jsonb(t) ORDER BY t.user_id,t.id) FROM travel_trips t WHERE t.user_id=ANY($1)),
 'members',(SELECT jsonb_agg(to_jsonb(m) ORDER BY m.user_id,m.trip_id,m.member_id) FROM travel_trip_members m WHERE m.user_id=ANY($1)),
 'notes',(SELECT jsonb_agg(to_jsonb(n) ORDER BY n.user_id,n.id) FROM travel_journal_notes n WHERE n.user_id=ANY($1)))::text`, ids[:]).Scan(&out); err != nil {
			t.Fatal(err)
		}
		return out
	}
	views := func() []string {
		t.Helper()
		var out []string
		for _, actor := range []int{0, 4, 1, 2, 3} {
			for _, path := range []string{filter(0, trip), filter(1, trip), journal(0)} {
				out = append(out, string(req(actor, "GET", path, "", 200)))
			}
		}
		return out
	}
	fault := func(table, event, predicate string, attempt func()) {
		t.Helper()
		before, beforeViews := snapshot(), views()
		ident := fmt.Sprintf("journal_commit_fixture_%d", ids[0])
		exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture journal commit fault'; END $$")
		defer func() {
			if _, e := db.Exec(context.Background(), "DROP FUNCTION "+ident+"()"); e != nil {
				t.Error(e)
			}
		}()
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", ident, event, table, predicate, ident))
		defer func() {
			if _, e := db.Exec(context.Background(), "DROP TRIGGER "+ident+" ON "+table); e != nil {
				t.Error(e)
			}
		}()
		attempt()
		if snapshot() != before || !slices.Equal(views(), beforeViews) {
			t.Fatal("journal fault changed rows or visibility")
		}
		events(travelScopeJournal)
	}
	fault("travel_journal_notes", "INSERT", fmt.Sprintf("NEW.user_id=%d AND NEW.id='%s'::uuid", ids[0], ownPrivate), func() { req(0, "PUT", base+ownPrivate+"?version=new", link("Private", trip, false), 503) })
	req(4, "PUT", base+ownPrivate+"?version=new", link("Private", trip, false), 204)
	events(travelScopeJournal, 0)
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
	events("") // Drain earlier successful fixture writes.
	oldVersion := v.UpdatedAt
	editPath := base + ownPrivate + "?version=" + url.QueryEscape(oldVersion)
	fault("travel_journal_notes", "UPDATE", fmt.Sprintf("NEW.user_id=%d AND NEW.id='%s'::uuid", ids[0], ownPrivate), func() {
		req(0, "PUT", editPath, `{"day":"2026-12-24","note":"Legacy edit"}`, 503)
	})
	req(4, "PUT", editPath, `{"day":"2026-12-24","note":"Legacy edit"}`, 204)
	events(travelScopeJournal, 0)
	v = note(0, filter(0, trip), ownPrivate)
	if v.UpdatedAt == oldVersion || note(4, filter(0, trip), ownPrivate).UpdatedAt != v.UpdatedAt {
		t.Fatal("journal version did not synchronize")
	}
	updated := snapshot()
	req(0, "PUT", editPath, `{"day":"2026-12-24","note":"Stale edit","shared":true}`, 409)
	req(0, "DELETE", editPath, "", 409)
	if snapshot() != updated {
		t.Fatal("stale edit or delete mutated journal")
	}
	events(travelScopeJournal)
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
	events("") // Membership leave sent resources invalidations.
	var linked, unrelated string
	if e := db.QueryRow(ctx, `SELECT COALESCE(jsonb_agg(to_jsonb(n) ORDER BY user_id,id),'[]')::text FROM travel_journal_notes n WHERE trip_owner_id=$1 AND trip_id=$2::uuid`, ids[0], trip).Scan(&linked); e != nil {
		t.Fatal(e)
	}
	otherRows := func() string {
		t.Helper()
		var result string
		if e := db.QueryRow(ctx, `SELECT jsonb_agg(to_jsonb(n) ORDER BY n.user_id,n.id)::text FROM travel_journal_notes n WHERE n.user_id=ANY($1) AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements($2::jsonb) o WHERE (o->>'user_id')::bigint=n.user_id AND (o->>'id')::uuid=n.id)`, ids[:], linked).Scan(&result); e != nil {
			t.Fatal(e)
		}
		return result
	}
	unrelated = otherRows()
	tripPath := "/api/feed/travel/me/trips/" + trip
	fault("travel_trips", "DELETE", fmt.Sprintf("OLD.user_id=%d AND OLD.id='%s'::uuid", ids[0], trip), func() { req(0, "DELETE", tripPath, "", 503) })
	req(4, "DELETE", tripPath, "", 204)
	events(travelScopeTrips, 0, 2, 3) // Owner, pending and accepted remaining members; former member excluded.
	var detached int
	if err = db.QueryRow(ctx, `SELECT count(*) FROM jsonb_array_elements($1::jsonb) o JOIN travel_journal_notes n ON n.user_id=(o->>'user_id')::bigint AND n.id=(o->>'id')::uuid
 WHERE n.trip_id IS NULL AND n.trip_owner_id IS NULL AND NOT n.shared AND n.updated_at>(o->>'updated_at')::timestamptz
 AND (to_jsonb(n)-'trip_id'-'trip_owner_id'-'shared'-'updated_at')=(o-'trip_id'-'trip_owner_id'-'shared'-'updated_at')`, linked).Scan(&detached); err != nil || detached != 54 {
		t.Fatalf("detached notes preserved %d/54: %v", detached, err)
	}
	if otherRows() != unrelated {
		t.Fatal("unrelated journal changed")
	}
	var remaining int
	if err = db.QueryRow(ctx, `SELECT (SELECT count(*) FROM travel_trips WHERE user_id=$1 AND id=$2::uuid)+(SELECT count(*) FROM travel_trip_members WHERE user_id=$1 AND trip_id=$2::uuid)`, ids[0], trip).Scan(&remaining); err != nil || remaining != 0 {
		t.Fatal("deleted trip or membership remains", remaining, err)
	}
	afterDelete := snapshot()
	req(0, "DELETE", tripPath, "", 204)
	if snapshot() != afterDelete {
		t.Fatal("trip delete replay mutated journal")
	}
	events(travelScopeTrips)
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
	// An explicit unlink/title clear is distinct from an omitted old-client field.
	t.Run("explicit_unlink_and_identical_retry", func(t *testing.T) {
		original := note(4, filter(0, other), otherNote)
		if original.Title == nil || original.TripID == nil || original.TripOwnerID == nil {
			t.Fatal("missing original journal metadata", original)
		}
		const cleared = `{"day":"2026-12-24","note":"Other trip","title":null,"tripId":null,"shared":false}`
		req(0, "PUT", base+otherNote+"?version="+url.QueryEscape(original.UpdatedAt), cleared, 204)
		// A detached note remains reachable in the owner's unfiltered journal.
		var current travelNote
		var day, updated time.Time
		if err := db.QueryRow(ctx, `SELECT day,note,shared,title,trip_id::text,trip_owner_id,updated_at FROM travel_journal_notes WHERE user_id=$1 AND id=$2`, ids[0], otherNote).Scan(&day, &current.Note, &current.Shared, &current.Title, &current.TripID, &current.TripOwnerID, &updated); err != nil {
			t.Fatal(err)
		}
		currentVersion := updated.UTC().Format(time.RFC3339Nano)
		if day.Format("2006-01-02") != original.Day || current.Note != original.Note || current.Shared || current.Title != nil || current.TripID != nil || current.TripOwnerID != nil || currentVersion == original.UpdatedAt {
			t.Fatal("explicit clear lost content or kept stale metadata", current)
		}
		if len(read(4, filter(0, other)).Notes) != 0 {
			t.Fatal("unlinked note remained in the other trip")
		}
		after := snapshot()
		retry := base + otherNote + "?version=" + url.QueryEscape(currentVersion)
		req(4, "PUT", retry, cleared, 204)
		if snapshot() != after {
			t.Fatal("identical second-device retry changed journal rows or version")
		}
		req(4, "PUT", base+otherNote, `{"day":"2026-12-24","note":"Other trip","shared":false}`, 204)
		if snapshot() != after {
			t.Fatal("legacy retry restored cleared metadata or changed version")
		}
	})
	t.Run("journal_calendar_and_unicode_boundaries", func(t *testing.T) {
		id := uuid.NewString()
		longNote, longTitle := strings.Repeat("🧳", 2000), strings.Repeat("旅", 160)
		type fields struct {
			day, content, title string
		}
		write := func(v fields, status int) {
			t.Helper()
			raw, e := json.Marshal(map[string]any{"day": v.day, "note": v.content, "title": v.title, "shared": false})
			if e != nil {
				t.Fatal(e)
			}
			req(3, "PUT", base+id, string(raw), status)
		}
		for _, v := range []fields{
			{"1900-01-01", "  Hà Nội  ", "  Việt Nam  "},
			{"2000-02-29", longNote, longTitle},
			{"2028-02-29", "서울\n東京", ""},
			{"2100-12-31", "Último día", "Final"},
		} {
			write(v, 204)
			got := note(3, journal(3), id)
			title := strings.TrimSpace(v.title)
			if got.Day != v.day || got.Note != strings.TrimSpace(v.content) || got.Shared || len(got.Photos) != 0 ||
				(title == "" && got.Title != nil) || (title != "" && (got.Title == nil || *got.Title != title)) {
				t.Fatal("valid journal data did not round-trip", v.day)
			}
		}
		before := snapshot()
		for _, v := range []fields{
			{"1899-12-31", "Travel", "Title"},
			{"2101-01-01", "Travel", "Title"},
			{"1900-02-29", "Travel", "Title"},
			{"2100-02-29", "Travel", "Title"},
			{"2026-04-31", "Travel", "Title"},
			{"2026-12-24", "  ", "Title"},
			{"2026-12-24", longNote + "🧳", "Title"},
			{"2026-12-24", "Travel", longTitle + "旅"},
		} {
			write(v, 400)
			if snapshot() != before {
				t.Fatalf("rejected journal edit changed persisted data: %s", v.day)
			}
		}
	})
}
