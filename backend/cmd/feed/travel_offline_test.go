package main

import (
	"context"
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"reflect"
	"strings"
	"testing"
	"time"

	traveldomain "chatnet/cmd/feed/internal/travel"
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
	var sessionKeys []string
	var rateStart int64
	rateKeys := func(start, end int64) []string {
		var keys []string
		for bucket := start; bucket <= end; bucket++ {
			for _, uid := range ids {
				for _, scope := range []string{"travel-documents-write", "travel-offline", "travel-packing-write"} {
					keys = append(keys, fmt.Sprintf("chatnet:rate:feed:%s:%d:%d", scope, bucket, uid))
				}
			}
		}
		return keys
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		keys := sessionKeys
		if rateStart != 0 {
			keys = append(keys, rateKeys(rateStart, time.Now().Unix()/60)...)
		}
		if len(keys) == 0 {
			return
		}
		if e := rdb.Del(cleanup, keys...).Err(); e != nil {
			t.Error(e)
			return
		}
		if n, e := rdb.Exists(cleanup, keys...).Result(); e != nil || n != 0 {
			t.Error("offline fixture keys remain", e)
		}
	}()
	for i := range ids {
		names[i] = fmt.Sprintf("offline_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		keys := []string{
			fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[i], sid),
			fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[i], sid),
		}
		if n, e := rdb.Exists(ctx, keys...).Result(); e != nil || n != 0 {
			t.Fatal("offline fixture session keys occupied", e)
		}
		sessionKeys = append(sessionKeys, keys...)
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", names[i]+"-fixture", ids[i], sid)
		tokens[i], err = authx.Sign(secret, ids[i], names[i], names[i], sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	bucket := time.Now().Unix() / 60
	if n, e := rdb.Exists(ctx, rateKeys(bucket, bucket)...).Result(); e != nil || n != 0 {
		t.Fatal("offline fixture rate keys occupied", e)
	}
	rateStart = bucket
	trip := uuid.NewString()
	exec("INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2::uuid,'trip fixture','private destination','2026-12-24','2026-12-25')", ids[0], trip)
	fixtureRef := "offline-fixture-" + uuid.NewString()
	defer db.Exec(context.Background(), "DELETE FROM travel_document_file_cleanup WHERE storage_ref=$1", fixtureRef)
	defer db.Exec(context.Background(), "DELETE FROM travel_trips WHERE user_id=$1 AND id=$2::uuid", ids[0], trip)
	exec("INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) VALUES($1,$2::uuid,$3,TRUE),($1,$2::uuid,$4,FALSE)", ids[0], trip, ids[1], ids[2])
	exec("INSERT INTO travel_trip_places(user_id,trip_id,place_id) VALUES($1,$2::uuid,'vn-04')", ids[0], trip)
	stageIDs := make([]string, 100)
	for i := range stageIDs {
		stageIDs[i] = uuid.NewString()
		exec("INSERT INTO travel_trip_stages(user_id,trip_id,id,day,note,place_id,position) VALUES($1,$2::uuid,$3::uuid,'2026-12-24',$4,'vn-01',$5)", ids[0], trip, stageIDs[i], fmt.Sprintf("stage %d", i), i)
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
	for i, id := range stageIDs {
		for _, stages := range [][]travelStage{op.Stages, mp.Stages} {
			v := stages[i]
			if v.ID != id || v.Day != "2026-12-24" || v.Note != fmt.Sprintf("stage %d", i) ||
				v.Position == nil || *v.Position != i || v.PlaceID == nil || *v.PlaceID != "vn-01" || v.Version != 1 || v.Deleted {
				t.Fatalf("initial stage %d changed: %+v", i, v)
			}
		}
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
	// Clients may cache the exact body using strong, weak, or comma-separated
	// entity tags. Verify ordinary conditional requests without changing data.
	ownerTag := ow.Header().Get("ETag")
	if ownerTag != fmt.Sprintf("\"%x\"", sha256.Sum256(ow.Body.Bytes())) {
		t.Fatal("tag does not describe the exact response")
	}
	if !t.Run("offline conditional cache validators", func(t *testing.T) {
		for _, tc := range []struct {
			tag    string
			status int
		}{
			{ownerTag, 304},
			{"W/" + ownerTag, 304},
			{`"stale", W/` + ownerTag, 304},
			{ownerTag + `, "stale"`, 304},
			{"*", 304},
			{`"stale"`, 200},
			{`W/"stale", "older"`, 200},
			{strings.Trim(ownerTag, `"`), 200},
		} {
			before := time.Now().UTC().Add(time.Duration(offlineMaxAge) * time.Second).Truncate(time.Second)
			w := req(0, "GET", owner+"/offline-package", "", tc.tag, tc.status)
			after := time.Now().UTC().Add(time.Duration(offlineMaxAge) * time.Second).Truncate(time.Second)
			if w.Header().Get("ETag") != ownerTag || w.Header().Get("Vary") != "Authorization" || w.Header().Get("Cache-Control") != "private, no-store" {
				t.Fatal("conditional response cache metadata mismatch")
			}
			expiry, e := time.Parse(time.RFC3339, w.Header().Get("X-Offline-Expires-At"))
			if e != nil || expiry.Before(before) || expiry.After(after) {
				t.Fatalf("unexpected offline expiry %v: %v", expiry, e)
			}
			if tc.status == 304 {
				if w.Body.Len() != 0 {
					t.Fatal("conditional response sent an unchanged body")
				}
			} else if w.Body.String() != ow.Body.String() || w.Header().Get("Content-Type") != "application/json" {
				t.Fatal("stale cache validator did not return the exact package")
			}
		}
	}) {
		t.FailNow()
	}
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
	hiddenPackage := parse(hidden)
	if len(hiddenPackage.Documents) != 1 || len(hiddenPackage.Files) != 0 {
		t.Fatal("document revocation not reflected")
	}
	if len(hiddenPackage.Stages) != len(mp.Stages) ||
		hiddenPackage.Stages[0].ID != stageIDs[0] || hiddenPackage.Stages[0].Note != "edited" ||
		hiddenPackage.Stages[0].Version != mp.Stages[0].Version+2 {
		t.Fatal("stage edit did not preserve identity and advance version")
	}
	for i := 1; i < len(stageIDs); i++ {
		if !reflect.DeepEqual(hiddenPackage.Stages[i], mp.Stages[i]) {
			t.Fatalf("unrelated stage %d changed after edit", i)
		}
	}
	// Capacity errors must never advertise a partial package or validate stale data.
	assertTooLarge := func(w *httptest.ResponseRecorder) {
		t.Helper()
		var e map[string]any
		if err := json.Unmarshal(w.Body.Bytes(), &e); err != nil || len(e) != 1 || e["error"] != "offline package too large" ||
			w.Header().Get("ETag") != "" || w.Header().Get("X-Offline-Expires-At") != "" ||
			w.Header().Get("Cache-Control") != "private, no-store" {
			t.Fatal("oversized package exposed data or cache metadata")
		}
	}
	if !t.Run("document capacity is scoped to viewer", func(t *testing.T) {
		const insertDocuments = `INSERT INTO travel_documents(user_id,trip_id,id,creator_id,kind,name,shared)
			SELECT $1,$2::uuid,gen_random_uuid(),$1,'other','capacity document '||i,false FROM generate_series($3::int,$4::int)i`
		exec(insertDocuments, ids[0], trip, 1, offlineMaxItems-2)
		capOwner := req(0, "GET", owner+"/offline-package", "", "", 200)
		if len(parse(capOwner).Documents) != offlineMaxItems {
			t.Fatal("owner package at cap was truncated")
		}
		exec(insertDocuments, ids[0], trip, offlineMaxItems-1, offlineMaxItems-1)
		assertTooLarge(req(0, "GET", owner+"/offline-package", "", capOwner.Header().Get("ETag"), 413))
		if w := req(1, "GET", member+"/offline-package", "", hidden.Header().Get("ETag"), 304); w.Body.Len() != 0 {
			t.Fatal("private documents changed the member package")
		}
		exec("UPDATE travel_documents SET shared=true WHERE user_id=$1 AND trip_id=$2::uuid AND name LIKE 'capacity document %'", ids[0], trip)
		capMember := req(1, "GET", member+"/offline-package", "", hidden.Header().Get("ETag"), 200)
		p := parse(capMember)
		if len(p.Documents) != offlineMaxItems || len(p.Files) != 0 ||
			strings.Contains(capMember.Body.String(), "owner secret") || strings.Contains(capMember.Body.String(), "concurrent ticket") {
			t.Fatal("member package at cap was truncated or leaked private documents")
		}
		seen := make(map[string]bool, len(p.Documents))
		for _, d := range p.Documents {
			seen[d.Name] = true
		}
		for i := 1; i < offlineMaxItems; i++ {
			if !seen[fmt.Sprintf("capacity document %d", i)] {
				t.Fatalf("missing eligible document %d", i)
			}
		}
		if !seen["member secret"] || len(seen) != offlineMaxItems {
			t.Fatal("member-owned document missing or duplicated")
		}
		exec(insertDocuments, ids[0], trip, offlineMaxItems, offlineMaxItems)
		exec("UPDATE travel_documents SET shared=true WHERE user_id=$1 AND trip_id=$2::uuid AND name=$3", ids[0], trip, fmt.Sprintf("capacity document %d", offlineMaxItems))
		assertTooLarge(req(1, "GET", member+"/offline-package", "", capMember.Header().Get("ETag"), 413))
		assertTooLarge(req(1, "GET", member+"/offline-package", "", "*", 413))
		exec("DELETE FROM travel_documents WHERE user_id=$1 AND trip_id=$2::uuid AND name=$3", ids[0], trip, fmt.Sprintf("capacity document %d", offlineMaxItems))
		if w := req(1, "GET", member+"/offline-package", "", capMember.Header().Get("ETag"), 304); w.Body.Len() != 0 {
			t.Fatal("restored package did not match its cache validator")
		}
		exec("DELETE FROM travel_documents WHERE user_id=$1 AND trip_id=$2::uuid AND name LIKE 'capacity document %'", ids[0], trip)
	}) {
		return
	}
	if !t.Run("stage capacity excludes soft deleted rows", func(t *testing.T) {
		exec(`INSERT INTO travel_trip_stages(user_id,trip_id,id,day,note,position)
			SELECT $1,$2::uuid,gen_random_uuid(),'2026-12-24','capacity stage '||i,i FROM generate_series(100,$3::int)i`,
			ids[0], trip, offlineMaxItems-1)
		capMember := req(1, "GET", member+"/offline-package", "", hidden.Header().Get("ETag"), 200)
		p := parse(capMember)
		if len(p.Stages) != offlineMaxItems {
			t.Fatal("stage package at cap was truncated")
		}
		for i := range stageIDs {
			if !reflect.DeepEqual(p.Stages[i], hiddenPackage.Stages[i]) {
				t.Fatalf("existing stage %d changed at capacity", i)
			}
		}
		for i := 100; i < offlineMaxItems; i++ {
			if p.Stages[i].Note != fmt.Sprintf("capacity stage %d", i) {
				t.Fatalf("missing or misordered stage %d", i)
			}
		}
		extra := uuid.NewString()
		exec("INSERT INTO travel_trip_stages(user_id,trip_id,id,day,note,position) VALUES($1,$2::uuid,$3::uuid,'2026-12-24','overflow stage',$4)", ids[0], trip, extra, offlineMaxItems)
		assertTooLarge(req(1, "GET", member+"/offline-package", "", capMember.Header().Get("ETag"), 413))
		assertTooLarge(req(1, "GET", member+"/offline-package", "", "*", 413))
		exec("UPDATE travel_trip_stages SET deleted_at=now() WHERE user_id=$1 AND trip_id=$2::uuid AND id=$3::uuid", ids[0], trip, extra)
		if w := req(1, "GET", member+"/offline-package", "", capMember.Header().Get("ETag"), 304); w.Body.Len() != 0 {
			t.Fatal("soft-deleted stage still counted against capacity")
		}
	}) {
		return
	}
	// Remove only the capacity fixture stages before exercising the next section.
	exec("DELETE FROM travel_trip_stages WHERE user_id=$1 AND trip_id=$2::uuid AND position>=100", ids[0], trip)
	if !t.Run("expense capacity preserves integer shares", func(t *testing.T) {
		const insertExpenses = `WITH inserted AS (
			INSERT INTO travel_expenses(user_id,trip_id,id,creator_id,paid_by,name,amount_minor,currency,day,split_method,create_hash)
			SELECT $1,$2::uuid,gen_random_uuid(),$1,$1,'capacity expense '||i,
				CASE WHEN i%2=0 THEN $6::bigint ELSE 101 END,CASE WHEN i%2=0 THEN 'JPY' ELSE 'USD' END,
				'2026-12-24','equal',repeat('0',64) FROM generate_series($4::int,$5::int)i
			RETURNING id,amount_minor
		)
		INSERT INTO travel_expense_shares(user_id,trip_id,expense_id,participant_id,amount_minor)
		SELECT $1,$2::uuid,id,$1,amount_minor/2+amount_minor%2 FROM inserted
		UNION ALL SELECT $1,$2::uuid,id,$3,amount_minor/2 FROM inserted`
		exec(insertExpenses, ids[0], trip, ids[1], 1, offlineMaxItems-1, traveldomain.MaxExpenseMinor)
		// Refresh statistics after synthetic bulk seeding, as in volume tests.
		exec("ANALYZE travel_expenses; ANALYZE travel_expense_shares")
		capOwner := req(0, "GET", owner+"/offline-package", "", "", 200)
		p := parse(capOwner)
		if len(p.Expenses) != offlineMaxItems || len(p.Stages) != 100 {
			t.Fatal("expense section truncated or unrelated stages changed")
		}
		seen := make(map[string]travelExpense, len(p.Expenses))
		for _, e := range p.Expenses {
			seen[e.Name] = e
		}
		for i := 1; i < offlineMaxItems; i++ {
			e, ok := seen[fmt.Sprintf("capacity expense %d", i)]
			amount, currency := int64(101), "USD"
			if i%2 == 0 {
				amount, currency = traveldomain.MaxExpenseMinor, "JPY"
			}
			if !ok || e.AmountMinor != amount || e.Currency != currency || e.PaidBy != ids[0] ||
				e.CreatorID != ids[0] || e.Version != 1 || e.SplitMethod != "equal" || len(e.Participants) != 2 ||
				e.Participants[0].UserID != ids[0] || e.Participants[0].AmountMinor != amount/2+amount%2 ||
				e.Participants[1].UserID != ids[1] || e.Participants[1].AmountMinor != amount/2 {
				t.Fatalf("incorrect expense or shares at %d", i)
			}
		}
		lunch := seen["Lunch"]
		if len(seen) != offlineMaxItems || lunch.AmountMinor != 100 || lunch.Currency != "USD" ||
			len(lunch.Participants) != 2 || lunch.Participants[0].AmountMinor != 50 || lunch.Participants[1].AmountMinor != 50 {
			t.Fatal("original expense changed")
		}
		capMember := req(1, "GET", member+"/offline-package", "", "", 200)
		ownerExpenses, err := json.Marshal(p.Expenses)
		if err != nil {
			t.Fatal(err)
		}
		memberExpenses, err := json.Marshal(parse(capMember).Expenses)
		if err != nil || string(memberExpenses) != string(ownerExpenses) {
			t.Fatal("owner/member expense snapshots disagree")
		}
		exec(insertExpenses, ids[0], trip, ids[1], offlineMaxItems, offlineMaxItems, traveldomain.MaxExpenseMinor)
		assertTooLarge(req(0, "GET", owner+"/offline-package", "", capOwner.Header().Get("ETag"), 413))
		assertTooLarge(req(0, "GET", owner+"/offline-package", "", "*", 413))
		assertTooLarge(req(1, "GET", member+"/offline-package", "", capMember.Header().Get("ETag"), 413))
		exec("UPDATE travel_expenses SET deleted_at=now() WHERE user_id=$1 AND trip_id=$2::uuid AND name=$3", ids[0], trip, fmt.Sprintf("capacity expense %d", offlineMaxItems))
		if w := req(0, "GET", owner+"/offline-package", "", capOwner.Header().Get("ETag"), 304); w.Body.Len() != 0 {
			t.Fatal("soft-deleted expense still counted against capacity")
		}
	}) {
		return
	}
	exec("UPDATE travel_trip_members SET accepted=false WHERE user_id=$1 AND trip_id=$2::uuid AND member_id=$3", ids[0], trip, ids[1])
	req(1, "GET", member+"/offline-package", "", hidden.Header().Get("ETag"), 404)
}
