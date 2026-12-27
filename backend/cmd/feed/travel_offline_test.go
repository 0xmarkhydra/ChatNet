package main

import (
	"context"
	"crypto/sha256"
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

func TestTravelOfflineIntegration(t *testing.T) {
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
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	const secret = "offline-fixture"
	var ids [4]int64
	var names, tokens [4]string
	for i := range ids {
		names[i] = fmt.Sprintf("offline_%d_%d", time.Now().UnixNano(), i)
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
	exec("INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2::uuid,'trip fixture','private destination','2026-12-24','2026-12-25')", ids[0], trip)
	fixtureRef := "offline-fixture-" + uuid.NewString()
	defer db.Exec(context.Background(), "DELETE FROM travel_document_file_cleanup WHERE storage_ref=$1", fixtureRef)
	defer db.Exec(context.Background(), "DELETE FROM travel_trips WHERE user_id=$1 AND id=$2::uuid", ids[0], trip)
	exec("INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) VALUES($1,$2::uuid,$3,TRUE),($1,$2::uuid,$4,FALSE)", ids[0], trip, ids[1], ids[2])
	exec("INSERT INTO travel_trip_places(user_id,trip_id,place_id) VALUES($1,$2::uuid,'vn-04')", ids[0], trip)
	for i := 0; i < 100; i++ {
		exec("INSERT INTO travel_trip_stages(user_id,trip_id,id,day,note,place_id,position) VALUES($1,$2::uuid,$3::uuid,'2026-12-24',$4,'vn-01',$5)", ids[0], trip, uuid.NewString(), fmt.Sprintf("stage %d", i), i)
	}
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.mountTravelPassport(mux)
	owner := "/api/feed/travel/me/trips/" + trip
	member := "/api/feed/travel/shared/" + names[0] + "/" + trip
	req := func(actor int, method, path, body, etag string, status int) *httptest.ResponseRecorder {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		if actor >= 0 {
			r.Header.Set("Authorization", "Bearer "+tokens[actor])
		}
		r.Header.Set("Content-Type", "application/json")
		if etag != "" {
			r.Header.Set("If-None-Match", etag)
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s %s: got %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w
	}
	// Use the normal endpoints to verify package policy matches each component.
	req(0, "PUT", owner+"/packing/"+uuid.NewString(), `{"name":"owner only","packed":true}`, "", 200)
	req(1, "PUT", member+"/packing/"+uuid.NewString(), `{"name":"member only","packed":false}`, "", 200)
	req(0, "POST", owner+"/documents", `{"kind":"ticket","name":"owner secret","shared":false}`, "", 201)
	req(1, "POST", member+"/documents", `{"kind":"hotel","name":"member secret","shared":false}`, "", 201)
	docResp := req(0, "POST", owner+"/documents", `{"kind":"ticket","name":"shared ticket","shared":true}`, "", 201)
	var doc travelDocument
	if e := json.Unmarshal(docResp.Body.Bytes(), &doc); e != nil {
		t.Fatal(e)
	}
	// A fixture attachment metadata row only; no provider or file transfer.
	exec("UPDATE travel_documents SET storage_ref=$4,file_name='ticket.pdf',content_type='application/pdf',size_bytes=123 WHERE user_id=$1 AND trip_id=$2::uuid AND id=$3::uuid", ids[0], trip, doc.ID, fixtureRef)
	req(0, "POST", owner+"/expenses", fmt.Sprintf(`{"id":"%s","name":"Lunch","amountMinor":100,"currency":"USD","paidBy":%d,"day":"2026-12-24","splitMethod":"equal","participants":[{"userId":%d},{"userId":%d}]}`, uuid.NewString(), ids[0], ids[0], ids[1]), "", 201)
	parse := func(w *httptest.ResponseRecorder) travelOfflinePackage {
		t.Helper()
		var p travelOfflinePackage
		if e := json.Unmarshal(w.Body.Bytes(), &p); e != nil {
			t.Fatal(e)
		}
		return p
	}
	ow := req(0, "GET", owner+"/offline-package", "", "", 200)
	mw := req(1, "GET", member+"/offline-package", "", "", 200)
	op, mp := parse(ow), parse(mw)
	if len(op.Stages) != 100 || len(mp.Stages) != 100 || !op.CanEdit || mp.CanEdit {
		t.Fatal("stages or permissions")
	}
	if len(op.Places) != 2 || len(mp.Places) != 1 || op.Trip["destination"] != "private destination" || mp.Trip["destination"] != nil {
		t.Fatal("private trip details leaked")
	}
	if len(op.Documents) != 2 || len(mp.Documents) != 2 || strings.Contains(ow.Body.String(), "member secret") || strings.Contains(mw.Body.String(), "owner secret") {
		t.Fatal("private document leak")
	}
	if len(op.Files) != 1 || len(mp.Files) != 1 || op.Files[0].SizeBytes != 123 || strings.Contains(ow.Body.String(), fixtureRef) || strings.Contains(mw.Body.String(), fixtureRef) {
		t.Fatal("file manifest or storage ref leak")
	}
	if op.Packing.TotalCount != 1 || mp.Packing.TotalCount != 1 || op.Packing.Items[0].Name != "owner only" || mp.Packing.Items[0].Name != "member only" {
		t.Fatal("packing leak")
	}
	if len(op.Expenses) != 1 || len(mp.Expenses) != 1 || mp.Emergency.Version == "" || len(mp.Emergency.Countries) == 0 {
		t.Fatal("missing package sections")
	}
	etag := mw.Header().Get("ETag")
	if etag == "" || etag == ow.Header().Get("ETag") || mp.MaxAgeSeconds != offlineMaxAge {
		t.Fatal("bad cache metadata")
	}
	if _, e := time.Parse(time.RFC3339, mw.Header().Get("X-Offline-Expires-At")); e != nil {
		t.Fatal(e)
	}
	if w := req(1, "GET", member+"/offline-package", "", etag, 304); w.Body.Len() != 0 {
		t.Fatal("304 includes body")
	}
	req(2, "GET", member+"/offline-package", "", etag, 404)
	req(3, "GET", member+"/offline-package", "", etag, 404)
	req(-1, "GET", member+"/offline-package", "", etag, 401)
	// Observe a real reader paused between the stage and document queries,
	// then commit changes to three sections together. Repeatable read must
	// return the old coherent package, not old stages mixed with new files.
	if !t.Run("offline snapshot across concurrent commit", func(t *testing.T) {
		writer, err := db.Begin(ctx)
		if err != nil {
			t.Fatal(err)
		}
		defer writer.Rollback(ctx)
		if _, err = writer.Exec(ctx, "LOCK TABLE travel_documents IN ACCESS EXCLUSIVE MODE"); err != nil {
			t.Fatal(err)
		}
		var holder int
		if err = writer.QueryRow(ctx, "SELECT pg_backend_pid()").Scan(&holder); err != nil {
			t.Fatal(err)
		}
		requestCtx, stop := context.WithTimeout(ctx, 12*time.Second)
		defer stop()
		result := make(chan *httptest.ResponseRecorder, 1)
		go func() {
			r := httptest.NewRequest("GET", member+"/offline-package", nil).WithContext(requestCtx)
			r.Header.Set("Authorization", "Bearer "+tokens[1])
			w := httptest.NewRecorder()
			mux.ServeHTTP(w, r)
			result <- w
		}()
		wait, end := context.WithTimeout(ctx, 5*time.Second)
		defer end()
		for {
			var blocked bool
			if err = db.QueryRow(wait, `SELECT EXISTS(SELECT 1 FROM pg_stat_activity a WHERE $1::int=ANY(pg_blocking_pids(a.pid)) AND a.query LIKE '%FROM travel_documents d%')`, holder).Scan(&blocked); err != nil {
				t.Fatal("reader did not reach document query", err)
			}
			if blocked {
				break
			}
			select {
			case <-wait.Done():
				t.Fatal("reader did not block on the document section")
			case <-time.After(10 * time.Millisecond):
			}
		}
		for _, change := range []struct {
			q    string
			args []any
		}{
			{"UPDATE travel_trip_stages SET note='concurrent stage',version=version+1 WHERE user_id=$1 AND trip_id=$2::uuid AND position=0", []any{ids[0], trip}},
			{"UPDATE travel_documents SET name='concurrent ticket' WHERE user_id=$1 AND trip_id=$2::uuid AND id=$3::uuid", []any{ids[0], trip, doc.ID}},
			{"UPDATE travel_packing_items SET name='concurrent packing' WHERE trip_owner_id=$1 AND trip_id=$2::uuid AND user_id=$3", []any{ids[0], trip, ids[1]}},
		} {
			tag, err := writer.Exec(wait, change.q, change.args...)
			if err != nil || tag.RowsAffected() != 1 {
				t.Fatal("fixture update failed", err)
			}
		}
		if err = writer.Commit(wait); err != nil {
			t.Fatal(err)
		}
		var historical *httptest.ResponseRecorder
		select {
		case historical = <-result:
		case <-requestCtx.Done():
			t.Fatal("offline reader did not complete")
		}
		if historical.Code != 200 || historical.Header().Get("ETag") != etag || historical.Body.String() != mw.Body.String() {
			t.Fatal("in-flight package mixed database snapshots")
		}
		fresh := req(1, "GET", member+"/offline-package", "", etag, 200)
		p := parse(fresh)
		found := false
		for _, d := range p.Documents {
			if d.ID == doc.ID && d.Name == "concurrent ticket" {
				found = true
			}
		}
		if fresh.Header().Get("ETag") == etag ||
			fresh.Header().Get("ETag") != fmt.Sprintf("\"%x\"", sha256.Sum256(fresh.Body.Bytes())) ||
			p.Stages[0].Note != "concurrent stage" || p.Stages[0].Version != mp.Stages[0].Version+1 ||
			!found || len(p.Packing.Items) != 1 || p.Packing.Items[0].Name != "concurrent packing" ||
			len(p.Files) != 1 || strings.Contains(fresh.Body.String(), fixtureRef) || strings.Contains(fresh.Body.String(), "owner secret") {
			t.Fatal("subsequent package did not contain the coherent new snapshot")
		}
		etag = fresh.Header().Get("ETag")
		if w := req(1, "GET", member+"/offline-package", "", etag, 304); w.Body.Len() != 0 {
			t.Fatal("fresh cache validator returned unexpected body")
		}
	}) {
		return
	}
	exec("UPDATE travel_trip_stages SET note='edited',version=version+1 WHERE user_id=$1 AND trip_id=$2::uuid AND position=0", ids[0], trip)
	changed := req(1, "GET", member+"/offline-package", "", etag, 200)
	if changed.Header().Get("ETag") == etag || parse(changed).Stages[0].Note != "edited" {
		t.Fatal("stale package")
	}
	exec("UPDATE travel_documents SET shared=false WHERE user_id=$1 AND trip_id=$2::uuid AND id=$3::uuid", ids[0], trip, doc.ID)
	hidden := req(1, "GET", member+"/offline-package", "", changed.Header().Get("ETag"), 200)
	if len(parse(hidden).Documents) != 1 || len(parse(hidden).Files) != 0 {
		t.Fatal("document revocation not reflected")
	}
	exec("UPDATE travel_trip_members SET accepted=false WHERE user_id=$1 AND trip_id=$2::uuid AND member_id=$3", ids[0], trip, ids[1])
	req(1, "GET", member+"/offline-package", "", hidden.Header().Get("ETag"), 404)
}
