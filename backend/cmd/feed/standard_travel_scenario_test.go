package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"reflect"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/objectstore"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

type standardTravelScenario struct {
	Version                   int
	Actors, Accepted, Pending []string
	Blocks                    [][2]string
	Trips                     []struct {
		Key string
		travelTrip
	}
	Stages  []struct{ Key, Day, Note, EditedNote, PlaceID string }
	Packing []struct {
		Key, Actor, Name string
		Packed           bool
	}
	Journal []struct {
		Key, Note string
		Shared    bool
		VisibleTo []string
	}
	Documents []struct {
		Key, Actor, Name, Kind string
		Shared, File           bool
		VisibleTo              []string
	}
	Expenses []struct {
		Key, Name, Currency, PaidBy, SplitMethod string
		AmountMinor                              int64
		Participants                             []string
		Shares                                   map[string]int64
	}
	Balances   map[string]map[string]int64
	Settlement struct {
		From, To, Currency string
		AmountMinor        int64
		ConfirmedBalances  map[string]int64
	}
	ExpenseEdit struct {
		Key              string
		AmountMinor      int64
		Shares, Balances map[string]int64
	}
}

// A small real-service fixture makes the relationship between itinerary,
// packing, documents, cost sharing and offline replay explicit.
func TestStandardTravelScenarioIntegration(t *testing.T) {
	raw, e := os.ReadFile("testdata/standard-travel-v1/scenario.json")
	if e != nil {
		t.Fatal(e)
	}
	var data standardTravelScenario
	if e = json.Unmarshal(raw, &data); e != nil {
		t.Fatal(e)
	}
	if data.Version != 1 || len(data.Actors) != 6 || len(data.Trips) != 2 || len(data.Stages) != 2 || len(data.Packing) != 4 || len(data.Documents) != 3 || len(data.Expenses) != 3 || len(data.Journal) != 2 {
		t.Fatal("incomplete scenario")
	}
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	cfg, e := pgxpool.ParseConfig(dsn)
	if e != nil {
		t.Fatal(e)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") && cfg.ConnConfig.Database != "chatnet_it" {
		t.Fatal("requires disposable test database")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, e := pgxpool.NewWithConfig(ctx, cfg)
	if e != nil {
		t.Fatal(e)
	}
	defer db.Close()
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	actors := map[string]int64{}
	names, tokens := map[string]string{}, map[string]string{}
	trips := map[string]string{}
	const secret = "standard-travel-fixture"
	marker := "qa_travel_" + strings.ReplaceAll(uuid.NewString(), "-", "")[:16]
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 15*time.Second)
		defer stop()
		for _, uid := range actors {
			if _, e := db.Exec(cleanup, "DELETE FROM users WHERE id=$1", uid); e != nil {
				t.Errorf("cleanup actor: %v", e)
			}
		}
		for _, uid := range actors {
			if _, e := db.Exec(cleanup, "DELETE FROM travel_document_file_cleanup WHERE creator_id=$1", uid); e != nil {
				t.Errorf("cleanup fixture document outbox: %v", e)
			}
		}
	}()
	// Remove only rate and session keys owned by this scenario. Keep
	// real counters in place while requests and migration replay execute.
	var sessionKeys []string
	var rateStart int64
	rateScopes := []string{
		"travel-documents-list", "travel-documents-write", "travel-invite-write", "travel-member-write",
		"travel-note-write", "travel-notes", "travel-offline", "travel-packing-write",
		"travel-settings", "travel-stage-editor", "travel-stage-write", "travel-stages", "travel-trip", "travel-trips-list",
	}
	rateKeys := func(start, end int64) []string {
		var keys []string
		for bucket := start; bucket <= end; bucket++ {
			for _, uid := range actors {
				for _, scope := range rateScopes {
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
			t.Error("standard travel fixture keys remain", e)
		}
	}()
	for _, a := range data.Actors {
		name := marker + "_" + a
		var uid int64
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$3) RETURNING id", name+"@example.invalid", name, a).Scan(&uid); e != nil {
			t.Fatal(e)
		}
		actors[a] = uid
		names[a] = name
		sid := uuid.NewString()
		keys := []string{
			fmt.Sprintf("chatnet:auth:session:active:%d:%s", uid, sid),
			fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", uid, sid),
		}
		if n, e := rdb.Exists(ctx, keys...).Result(); e != nil || n != 0 {
			t.Fatal("standard travel session keys already exist", e)
		}
		sessionKeys = append(sessionKeys, keys...)
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+interval '1 hour',$3::uuid)", marker+"-"+a, uid, sid)
		tokens[a], e = authx.Sign(secret, uid, name, a, sid)
		if e != nil {
			t.Fatal(e)
		}
	}
	bucket := time.Now().Unix() / 60
	if n, e := rdb.Exists(ctx, rateKeys(bucket, bucket)...).Result(); e != nil || n != 0 {
		t.Fatal("standard travel rate keys already exist", e)
	}
	rateStart = bucket
	for _, p := range data.Blocks {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", actors[p[0]], actors[p[1]])
	}

	// Only fake local object storage receives the generated synthetic ticket.
	// The actual upload/download handler transfers its full bytes.
	pdf := []byte("%PDF-1.7\nQA synthetic ticket; no personal data\n")
	var mu sync.Mutex
	objects := map[string][]byte{}
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		mu.Lock()
		defer mu.Unlock()
		switch r.Method {
		case "PUT":
			b, e := io.ReadAll(io.LimitReader(r.Body, 4096))
			if e != nil || !bytes.Equal(b, pdf) {
				t.Error("unexpected document bytes")
				w.WriteHeader(400)
				return
			}
			objects[r.URL.Path] = b
			w.WriteHeader(200)
		case "GET":
			b, ok := objects[r.URL.Path]
			if !ok {
				http.NotFound(w, r)
				return
			}
			w.Header().Set("Content-Type", "application/pdf")
			http.ServeContent(w, r, "fixture.pdf", time.Time{}, bytes.NewReader(b))
		case "DELETE":
			delete(objects, r.URL.Path)
			w.WriteHeader(204)
		default:
			t.Error("unexpected storage method")
			w.WriteHeader(405)
		}
	}))
	defer provider.Close()
	for k, v := range map[string]string{"S3_ENDPOINT": provider.URL, "S3_BUCKET": "fixture", "S3_REGION": "us-east-1", "S3_ACCESS_KEY_ID": "fixture", "S3_SECRET_ACCESS_KEY": "fixture", "S3_FORCE_PATH_STYLE": "true"} {
		t.Setenv(k, v)
	}
	store := objectstore.NewFromEnv()
	s := &server{db: db, redis: rdb, jwtSecret: secret, storage: store}
	mux := http.NewServeMux()
	s.mountTravelPassport(mux)
	request := func(actor, method, path, typ, etag string, body io.Reader, want int) *httptest.ResponseRecorder {
		t.Helper()
		r := httptest.NewRequest(method, path, body).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		if typ != "" {
			r.Header.Set("Content-Type", typ)
		}
		if etag != "" {
			r.Header.Set("If-None-Match", etag)
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("%s %s %s got %d want %d: %s", actor, method, path, w.Code, want, w.Body.String())
		}
		return w
	}
	call := func(actor, method, path string, body any, want int) []byte {
		t.Helper()
		b, e := json.Marshal(body)
		if e != nil {
			t.Fatal(e)
		}
		var reader io.Reader
		if body != nil {
			reader = bytes.NewReader(b)
		}
		return request(actor, method, path, "application/json", "", reader, want).Body.Bytes()
	}
	decode := func(b []byte, out any) {
		t.Helper()
		if e := json.Unmarshal(b, out); e != nil {
			t.Fatal(e)
		}
	}
	tripSpecs := make(map[string]travelTrip, len(data.Trips))
	checkTrip := func(got, want travelTrip) {
		t.Helper()
		if got.ID != want.ID || got.Title != want.Title || got.Destination != want.Destination ||
			got.StartDate != want.StartDate || got.EndDate != want.EndDate || got.Shared != want.Shared ||
			got.Current != want.Current || got.LookingForCompanion != want.LookingForCompanion || got.Cover != nil {
			t.Fatalf("trip content changed for %s", want.ID)
		}
	}
	for _, tr := range data.Trips {
		tr.ID = uuid.NewString()
		trips[tr.Key] = tr.ID
		p := "/api/feed/travel/me/trips/" + tr.ID
		var got travelTrip
		decode(call("owner", "PUT", p, tr.travelTrip, 200), &got)
		checkTrip(got, tr.travelTrip)
		tripSpecs[tr.ID] = tr.travelTrip
		decode(call("owner", "PUT", p, tr.travelTrip, 200), &got)
		checkTrip(got, tr.travelTrip)
	}
	own := "/api/feed/travel/me/trips/" + trips["shared"]
	shared := "/api/feed/travel/shared/" + names["owner"] + "/" + trips["shared"]
	private := "/api/feed/travel/shared/" + names["owner"] + "/" + trips["private"]
	invite := "/api/feed/travel/me/invitations/" + names["owner"] + "/" + trips["shared"]
	base := func(a string) string {
		if a == "owner" {
			return own
		}
		return shared
	}
	for _, a := range append(slices.Clone(data.Accepted), data.Pending...) {
		call("owner", "PUT", own+"/members/"+names[a], map[string]any{}, 204)
		call("owner", "PUT", own+"/members/"+names[a], map[string]any{}, 204)
		call(a, "GET", shared+"/stages", nil, 404)
		if slices.Contains(data.Accepted, a) {
			call(a, "PUT", invite, map[string]any{}, 204)
		}
	}
	for _, a := range []string{"blocked", "reverse"} {
		call("owner", "PUT", own+"/members/"+names[a], map[string]any{}, 404)
	}
	stageIDs := map[string]string{}
	for _, v := range data.Stages {
		stageIDs[v.Key] = uuid.NewString()
		body := map[string]any{"day": v.Day, "note": v.Note, "placeId": v.PlaceID}
		call("owner", "PUT", own+"/stages/"+stageIDs[v.Key], body, 204)
		call("owner", "PUT", own+"/stages/"+stageIDs[v.Key], body, 204)
	}
	stages := func(actor, path string) []travelStage {
		var out struct{ Stages []travelStage }
		decode(call(actor, "GET", path+"/stages", nil, 200), &out)
		return out.Stages
	}
	initialETag := request("friend", "GET", shared+"/offline-package", "", "", nil, 200).Header().Get("ETag")
	if initialETag == "" {
		t.Fatal("missing initial offline ETag")
	}
	initial := stages("friend", shared)
	if len(initial) != 2 {
		t.Fatal("stages missing", initial)
	}
	stageSnapshots := map[string]travelStage{}
	for i, spec := range data.Stages {
		v := initial[i]
		if v.ID != stageIDs[spec.Key] || v.Day != spec.Day || v.Note != spec.Note || v.PlaceID == nil || *v.PlaceID != spec.PlaceID || v.Position == nil || *v.Position != 0 || v.Version != 1 || v.UpdatedBy == nil || *v.UpdatedBy != actors["owner"] || v.UpdatedAt == nil || v.UpdatedAt.IsZero() || v.Deleted || v.StartsAt != nil || v.Name != nil || v.Done == nil || *v.Done || v.PostID != nil || len(v.Photos) != 0 {
			t.Fatal("initial stage metadata mismatch", spec.Key)
		}
		stageSnapshots[v.ID] = v
	}
	original := stageSnapshots[stageIDs["first"]]
	edit := map[string]any{"day": data.Stages[0].Day, "note": data.Stages[0].EditedNote, "placeId": data.Stages[0].PlaceID, "version": original.Version}
	call("friend", "PUT", shared+"/stages/"+original.ID, edit, 403)
	call("owner", "PUT", own+"/members/"+names["friend"]+"/editor", map[string]bool{"canEdit": true}, 200)
	call("friend", "PUT", shared+"/stages/"+original.ID, edit, 204)
	var friendConflict, ownerConflict struct{ Latest *travelStage }
	decode(call("friend", "PUT", shared+"/stages/"+original.ID, edit, 409), &friendConflict)
	decode(call("owner", "PUT", own+"/stages/"+original.ID, edit, 409), &ownerConflict)
	if friendConflict.Latest == nil || !reflect.DeepEqual(friendConflict.Latest, ownerConflict.Latest) {
		t.Fatal("two devices disagree on latest stage revision")
	}
	latest := *friendConflict.Latest
	wantStage := original
	editor := actors["friend"]
	wantStage.Note, wantStage.Version, wantStage.UpdatedBy, wantStage.UpdatedAt = data.Stages[0].EditedNote, original.Version+1, &editor, latest.UpdatedAt
	if latest.UpdatedAt == nil || latest.UpdatedAt.Before(*original.UpdatedAt) || !reflect.DeepEqual(latest, wantStage) {
		t.Fatal("stage edit changed unrelated metadata")
	}
	stageSnapshots[latest.ID] = latest
	// Keep a place in the owner's private saved-stops section, distinct from stages.
	call("owner", "PUT", own+"/places/vn-08", nil, 204)

	packIDs := map[string]string{}
	packSnapshots := map[string]packingList{}
	type packingAck struct {
		Item                    packingItem
		PackedCount, TotalCount int
	}
	for _, v := range data.Packing {
		packIDs[v.Key] = uuid.NewString()
		body := map[string]any{"name": v.Name, "packed": v.Packed}
		p := base(v.Actor) + "/packing/" + packIDs[v.Key]
		expected := packSnapshots[v.Actor]
		item := packingItem{ID: packIDs[v.Key], Name: v.Name, Packed: v.Packed, Position: len(expected.Items)}
		expected.Items = append(expected.Items, item)
		expected.TotalCount++
		if v.Packed {
			expected.PackedCount++
		}
		packSnapshots[v.Actor] = expected
		want := packingAck{Item: item, PackedCount: expected.PackedCount, TotalCount: expected.TotalCount}
		for range 2 {
			var ack packingAck
			decode(call(v.Actor, "PUT", p, body, 200), &ack)
			if ack != want {
				t.Fatal("packing write or replay metadata mismatch", v.Key)
			}
		}
	}
	var reordered packingList
	decode(call("owner", "PUT", own+"/packing/order", map[string]any{"itemIds": []string{packIDs["owner2"], packIDs["owner1"]}}, 200), &reordered)
	wantPacking := packSnapshots["owner"]
	wantPacking.Items[0], wantPacking.Items[1] = wantPacking.Items[1], wantPacking.Items[0]
	for i := range wantPacking.Items {
		wantPacking.Items[i].Position = i
	}
	if !reflect.DeepEqual(reordered, wantPacking) {
		t.Fatal("packing reorder changed item identity or content")
	}
	packSnapshots["owner"] = wantPacking
	call("owner", "PUT", own+"/packing/order", map[string]any{"itemIds": []string{packIDs["owner1"], packIDs["owner1"]}}, 400)

	journalIDs := map[string]string{}
	for _, j := range data.Journal {
		journalIDs[j.Key] = uuid.NewString()
		body := map[string]any{"day": data.Stages[0].Day, "note": j.Note, "shared": j.Shared, "tripId": trips["shared"]}
		call("owner", "PUT", "/api/feed/travel/me/journal/"+journalIDs[j.Key], body, 204)
		call("owner", "PUT", "/api/feed/travel/me/journal/"+journalIDs[j.Key], body, 204)
	}
	docIDs := map[string]string{}
	docSnapshots := make(map[string]travelDocument, len(data.Documents))
	for _, d := range data.Documents {
		body := map[string]any{"kind": d.Kind, "name": d.Name, "shared": d.Shared}
		var raw []byte
		p := base(d.Actor) + "/documents"
		if d.File {
			meta, e := json.Marshal(body)
			if e != nil {
				t.Fatal(e)
			}
			b, typ := documentTestMultipart(t, documentTestPart{"metadata", "", meta}, documentTestPart{"file", "fixture.pdf", pdf})
			raw = request(d.Actor, "POST", p, typ, "", bytes.NewReader(b), 201).Body.Bytes()
		} else {
			raw = call(d.Actor, "POST", p, body, 201)
		}
		var got travelDocument
		decode(raw, &got)
		docIDs[d.Key] = got.ID
		if got.ID == "" || got.Name != d.Name || got.Shared != d.Shared || strings.Contains(string(raw), "s3://") || strings.Contains(string(raw), "X-Amz-") {
			t.Fatal("document mismatch", d.Key)
		}
		if got.CreatorID != actors[d.Actor] || got.Kind != d.Kind || got.EventAt != nil ||
			got.BookingCode != "" || got.UpdatedAt.IsZero() || (got.Attachment != nil) != d.File {
			t.Fatal("document fields mismatch", d.Key)
		}
		docSnapshots[got.ID] = got
		if d.File {
			if got.Attachment == nil || got.Attachment.SizeBytes != int64(len(pdf)) ||
				got.Attachment.Name != "fixture.pdf" || got.Attachment.ContentType != "application/pdf" {
				t.Fatal("missing ticket file")
			}
			if b := request(d.Actor, "GET", got.Attachment.DownloadURL, "", "", nil, 200).Body.Bytes(); !bytes.Equal(b, pdf) {
				t.Fatal("incorrect file bytes")
			}
		}
	}

	expenseIDs := map[string]string{}
	expenseBodies := map[string]map[string]any{}
	expenseSnapshots := map[string]travelExpense{}
	checkShares := func(got travelExpense, want map[string]int64, amount int64) {
		t.Helper()
		if got.AmountMinor != amount || len(got.Participants) != len(want) {
			t.Fatal("expense projection mismatch", got)
		}
		sum := int64(0)
		seen := map[int64]bool{}
		for _, part := range got.Participants {
			found := false
			for a, v := range want {
				if actors[a] == part.UserID && v == part.AmountMinor {
					found = true
				}
			}
			if !found || seen[part.UserID] || part.Parts != nil {
				t.Fatal("expense share mismatch", part)
			}
			seen[part.UserID] = true
			sum += part.AmountMinor
		}
		if sum != amount {
			t.Fatal("expense shares do not conserve amount")
		}
	}
	for _, ex := range data.Expenses {
		id := uuid.NewString()
		expenseIDs[ex.Key] = id
		parts := []map[string]any{}
		for _, a := range ex.Participants {
			p := map[string]any{"userId": actors[a]}
			if ex.SplitMethod == "amount" {
				p["amountMinor"] = ex.Shares[a]
			}
			parts = append(parts, p)
		}
		body := map[string]any{"id": id, "name": ex.Name, "amountMinor": ex.AmountMinor, "currency": ex.Currency, "paidBy": actors[ex.PaidBy], "day": data.Stages[0].Day, "splitMethod": ex.SplitMethod, "participants": parts, "version": 0}
		expenseBodies[ex.Key] = body
		var got travelExpense
		decode(call("owner", "POST", own+"/expenses", body, 201), &got)
		if got.ID != id || got.Version != 1 || got.Currency != ex.Currency || got.CreatorID != actors["owner"] || got.Name != ex.Name || got.PaidBy != actors[ex.PaidBy] || got.Day != data.Stages[0].Day || got.SplitMethod != ex.SplitMethod {
			t.Fatal("expense metadata mismatch", ex.Key)
		}
		checkShares(got, ex.Shares, ex.AmountMinor)
		expenseSnapshots[got.ID] = got
		var replay travelExpense
		decode(call("owner", "POST", own+"/expenses", body, 200), &replay)
		checkShares(replay, ex.Shares, ex.AmountMinor)
		if !reflect.DeepEqual(replay, got) {
			t.Fatal("expense replay changed snapshot", ex.Key)
		}
	}
	var budget travelBudget
	decode(call("owner", "PUT", own+"/budgets/VND", map[string]any{"amountMinor": 500000, "version": 0}, 200), &budget)
	if budget != (travelBudget{Currency: "VND", AmountMinor: 500000, Version: 1}) {
		t.Fatal("budget creation metadata mismatch")
	}
	call("friend", "PUT", shared+"/budgets/VND", map[string]any{"amountMinor": 600000, "version": 1}, 403)
	call("owner", "PUT", own+"/budgets/VND", map[string]any{"amountMinor": 600000, "version": 0}, 409)
	checkBalances := func(actor string, want map[string]map[string]int64) {
		t.Helper()
		var v struct{ Currencies []currencyBalances }
		decode(call(actor, "GET", base(actor)+"/balances", nil, 200), &v)
		if len(v.Currencies) != len(want) {
			t.Fatal("currency count mismatch", v)
		}
		for _, c := range v.Currencies {
			expected, ok := want[c.Currency]
			if !ok {
				t.Fatal("unknown currency", c.Currency)
			}
			seen := map[int64]bool{}
			sum := int64(0)
			for _, b := range c.Balances {
				found := false
				for a, x := range expected {
					if actors[a] == b.UserID && x == b.AmountMinor {
						found = true
					}
				}
				if !found || seen[b.UserID] {
					t.Fatal("unexpected balance", c.Currency, b)
				}
				sum += b.AmountMinor
				seen[b.UserID] = true
			}
			for a, x := range expected {
				if x != 0 && !seen[actors[a]] {
					t.Fatal("missing balance", c.Currency, a)
				}
			}
			if sum != 0 {
				t.Fatal("nonzero balance sum")
			}
		}
	}
	checkBalances("owner", data.Balances)
	checkBalances("friend", data.Balances)
	checkBalances("member", data.Balances)
	st := data.Settlement
	sid := uuid.NewString()
	settle := map[string]any{"id": sid, "toUserId": actors[st.To], "currency": st.Currency, "amountMinor": st.AmountMinor}
	p := shared + "/settlements/" + sid
	var sent, settlementReplay travelSettlement
	decode(call(st.From, "POST", shared+"/settlements", settle, 201), &sent)
	if sent.ID != sid || sent.FromUserID != actors[st.From] || sent.ToUserID != actors[st.To] || sent.AmountMinor != st.AmountMinor || sent.Currency != st.Currency || sent.Status != "sent" || sent.CreatedAt.IsZero() || sent.ConfirmedAt != nil || sent.CancelledAt != nil || sent.CancelledBy != nil {
		t.Fatal("settlement creation metadata mismatch")
	}
	decode(call(st.From, "POST", shared+"/settlements", settle, 200), &settlementReplay)
	if !reflect.DeepEqual(settlementReplay, sent) {
		t.Fatal("settlement creation replay changed snapshot")
	}
	checkBalances("owner", data.Balances)
	call(st.From, "POST", p+"/confirm", nil, 403)
	call("stranger", "POST", p+"/confirm", nil, 404)
	var confirmed travelSettlement
	decode(call(st.To, "POST", own+"/settlements/"+sid+"/confirm", nil, 200), &confirmed)
	wantConfirmed := sent
	wantConfirmed.Status, wantConfirmed.ConfirmedAt = "confirmed", confirmed.ConfirmedAt
	if confirmed.ConfirmedAt == nil || confirmed.ConfirmedAt.Before(sent.CreatedAt) || !reflect.DeepEqual(confirmed, wantConfirmed) {
		t.Fatal("settlement confirmation changed original metadata")
	}
	settlementReplay = travelSettlement{}
	decode(call(st.To, "POST", own+"/settlements/"+sid+"/confirm", nil, 200), &settlementReplay)
	if !reflect.DeepEqual(settlementReplay, confirmed) {
		t.Fatal("settlement confirmation replay changed snapshot")
	}
	old := data.Balances[st.Currency]
	data.Balances[st.Currency] = st.ConfirmedBalances
	checkBalances("owner", data.Balances)
	var cancelled travelSettlement
	decode(call(st.From, "POST", p+"/cancel", nil, 200), &cancelled)
	wantCancelled := confirmed
	canceller := actors[st.From]
	wantCancelled.Status, wantCancelled.CancelledAt, wantCancelled.CancelledBy = "cancelled", cancelled.CancelledAt, &canceller
	if cancelled.CancelledAt == nil || cancelled.CancelledAt.Before(*confirmed.ConfirmedAt) || !reflect.DeepEqual(cancelled, wantCancelled) {
		t.Fatal("settlement cancellation changed historical metadata")
	}
	settlementReplay = travelSettlement{}
	decode(call(st.From, "POST", p+"/cancel", nil, 200), &settlementReplay)
	if !reflect.DeepEqual(settlementReplay, cancelled) {
		t.Fatal("settlement cancellation replay changed snapshot")
	}
	data.Balances[st.Currency] = old
	checkBalances("owner", data.Balances)
	call(st.To, "POST", own+"/settlements/"+sid+"/confirm", nil, 409)
	eb := expenseBodies[data.ExpenseEdit.Key]
	ep := own + "/expenses/" + expenseIDs[data.ExpenseEdit.Key]
	eb["amountMinor"] = data.ExpenseEdit.AmountMinor
	eb["version"] = 1
	var edited travelExpense
	decode(call("owner", "PUT", ep, eb, 200), &edited)
	checkShares(edited, data.ExpenseEdit.Shares, data.ExpenseEdit.AmountMinor)
	wantEdited := expenseSnapshots[expenseIDs[data.ExpenseEdit.Key]]
	wantEdited.AmountMinor, wantEdited.Version = data.ExpenseEdit.AmountMinor, wantEdited.Version+1
	wantEdited.Participants = edited.Participants
	if !reflect.DeepEqual(edited, wantEdited) {
		t.Fatal("expense edit changed unrelated metadata")
	}
	expenseSnapshots[edited.ID] = edited
	call("owner", "PUT", ep, eb, 409)
	data.Balances["JPY"] = data.ExpenseEdit.Balances
	// Reopen the service after replaying migrations, then compare cross-resource
	// visibility and persisted projections to the independent manifest.
	reopened, e := pgxpool.NewWithConfig(ctx, cfg.Copy())
	if e != nil {
		t.Fatal(e)
	}
	defer reopened.Close()
	if e = database.Migrate(ctx, reopened); e != nil {
		t.Fatal(e)
	}
	s = &server{db: reopened, redis: rdb, jwtSecret: secret, storage: store}
	mux = http.NewServeMux()
	s.mountTravelPassport(mux)
	checkBalances("owner", data.Balances)
	checkBalances("friend", data.Balances)
	checkBalances("member", data.Balances)
	var ownTrips struct{ Trips []travelTrip }
	decode(call("owner", "GET", "/api/feed/travel/passports/"+names["owner"]+"/trips", nil, 200), &ownTrips)
	if len(ownTrips.Trips) != 2 {
		t.Fatal("own trips missing", ownTrips)
	}
	seenTrips := make(map[string]bool, len(ownTrips.Trips))
	for _, tr := range ownTrips.Trips {
		want, ok := tripSpecs[tr.ID]
		if !ok || seenTrips[tr.ID] {
			t.Fatal("unexpected or duplicate owned trip")
		}
		checkTrip(tr, want)
		seenTrips[tr.ID] = true
	}
	var privatePackage travelOfflinePackage
	decode(call("owner", "GET", "/api/feed/travel/me/trips/"+trips["private"]+"/offline-package", nil, 200), &privatePackage)
	if privatePackage.Trip["id"] != trips["private"] || len(privatePackage.Stages) != 0 || len(privatePackage.Expenses) != 0 || len(privatePackage.Documents) != 0 || privatePackage.Packing.TotalCount != 0 {
		t.Fatal("private trip mixed with shared data")
	}
	changedOffline := request("friend", "GET", shared+"/offline-package", "", initialETag, nil, 200)
	if changedOffline.Header().Get("ETag") == initialETag {
		t.Fatal("stale offline package after edit")
	}
	for _, a := range data.Actors {
		visible := a == "owner" || slices.Contains(data.Accepted, a)
		if !visible {
			for _, suffix := range []string{"/stages", "/packing", "/documents", "/expenses", "/balances", "/offline-package"} {
				call(a, "GET", shared+suffix, nil, 404)
			}
		}
		if a != "owner" {
			call(a, "GET", private+"/offline-package", nil, 404)
		}
		var notes struct{ Notes []travelNote }
		decode(call(a, "GET", "/api/feed/travel/passports/"+names["owner"]+"/journal", nil, 200), &notes)
		expected := map[string]travelNote{}
		for _, j := range data.Journal {
			if slices.Contains(j.VisibleTo, a) {
				tid, owner := trips["shared"], actors["owner"]
				expected[journalIDs[j.Key]] = travelNote{Note: j.Note, Day: data.Stages[0].Day, Shared: j.Shared, TripID: &tid, TripOwnerID: &owner}
			}
		}
		if len(notes.Notes) != len(expected) {
			t.Fatal("journal visibility", a, notes)
		}
		for _, n := range notes.Notes {
			want, ok := expected[n.ID]
			if !ok || n.Note != want.Note || n.Day != want.Day || n.Shared != want.Shared ||
				n.TripID == nil || *n.TripID != *want.TripID || n.TripOwnerID == nil ||
				*n.TripOwnerID != *want.TripOwnerID || n.Title != nil || len(n.Photos) != 0 {
				t.Fatal("journal mismatch", a, n.ID)
			}
			if _, err := time.Parse(time.RFC3339Nano, n.UpdatedAt); err != nil {
				t.Fatal("invalid journal update time", n.ID)
			}
			delete(expected, n.ID)
		}
		if !visible {
			continue
		}
		var pkg travelOfflinePackage
		w := request(a, "GET", base(a)+"/offline-package", "", "", nil, 200)
		decode(w.Body.Bytes(), &pkg)
		if pkg.ViewerID != actors[a] || pkg.OwnerID != actors["owner"] || pkg.Trip["id"] != trips["shared"] || len(pkg.Stages) != 2 || len(pkg.Expenses) != 3 || len(pkg.Budgets) != 1 || pkg.Budgets[0] != budget || pkg.CanEdit != (a == "owner" || a == "friend") {
			t.Fatal("offline projection mismatch", a)
		}
		if (a == "owner") != (pkg.Trip["destination"] != nil) {
			t.Fatal("offline destination scope", a)
		}
		expectedPlaces := 2
		if a == "owner" {
			expectedPlaces = 3
		}
		if len(pkg.Places) != expectedPlaces {
			t.Fatal("offline place scope", a, pkg.Places)
		}
		seenStages := map[string]bool{}
		for _, v := range pkg.Stages {
			if seenStages[v.ID] {
				t.Fatal("duplicate stage", v.ID)
			}
			seenStages[v.ID] = true
			if want, ok := stageSnapshots[v.ID]; !ok || !reflect.DeepEqual(v, want) {
				t.Fatal("offline stage metadata mismatch", v.ID)
			}
		}
		expectedPack := map[string]string{}
		expectedPacked := map[string]bool{}
		packedCount := 0
		for _, v := range data.Packing {
			if v.Actor == a {
				expectedPack[packIDs[v.Key]] = v.Name
				expectedPacked[packIDs[v.Key]] = v.Packed
				if v.Packed {
					packedCount++
				}
			}
		}
		if pkg.Packing.TotalCount != len(expectedPack) || len(pkg.Packing.Items) != len(expectedPack) || pkg.Packing.PackedCount != packedCount {
			t.Fatal("packing visibility", a)
		}
		for _, v := range pkg.Packing.Items {
			if expectedPack[v.ID] != v.Name || expectedPacked[v.ID] != v.Packed {
				t.Fatal("packing mismatch", a, v)
			}
			delete(expectedPack, v.ID)
		}
		if !reflect.DeepEqual(pkg.Packing, packSnapshots[a]) {
			t.Fatal("offline packing metadata or order changed", a)
		}
		seenExpenses := map[string]bool{}
		for _, v := range pkg.Expenses {
			found := false
			for _, ex := range data.Expenses {
				if expenseIDs[ex.Key] == v.ID && ex.Name == v.Name && ex.Currency == v.Currency {
					found = true
					amount, shares := ex.AmountMinor, ex.Shares
					if ex.Key == data.ExpenseEdit.Key {
						amount, shares = data.ExpenseEdit.AmountMinor, data.ExpenseEdit.Shares
					}
					checkShares(v, shares, amount)
				}
			}
			if want, ok := expenseSnapshots[v.ID]; !found || seenExpenses[v.ID] || !ok || !reflect.DeepEqual(v, want) {
				t.Fatal("offline expense metadata mismatch", v.ID)
			}
			seenExpenses[v.ID] = true
		}
		expectedDocs := map[string]string{}
		for _, d := range data.Documents {
			if slices.Contains(d.VisibleTo, a) {
				expectedDocs[docIDs[d.Key]] = d.Name
			}
		}
		if len(pkg.Documents) != len(expectedDocs) {
			t.Fatal("offline document visibility", a)
		}
		for _, d := range pkg.Documents {
			want, ok := docSnapshots[d.ID]
			if !ok || expectedDocs[d.ID] != d.Name || d.CreatorID != want.CreatorID ||
				d.Kind != want.Kind || d.Shared != want.Shared || d.BookingCode != want.BookingCode ||
				d.EventAt != nil || !d.UpdatedAt.Equal(want.UpdatedAt) || (d.Attachment == nil) != (want.Attachment == nil) {
				t.Fatal("offline doc mismatch", a, d.ID)
			}
			if d.Attachment != nil && (d.Attachment.Name != want.Attachment.Name ||
				d.Attachment.ContentType != want.Attachment.ContentType || d.Attachment.SizeBytes != want.Attachment.SizeBytes) {
				t.Fatal("offline file metadata mismatch", d.ID)
			}
			delete(expectedDocs, d.ID)
		}
		if a == "owner" {
			if len(pkg.Files) != 1 || pkg.Files[0].SizeBytes != int64(len(pdf)) ||
				pkg.Files[0].Resource != "document" || pkg.Files[0].ResourceID != docIDs["private"] ||
				pkg.Files[0].Name != "fixture.pdf" || pkg.Files[0].ContentType != "application/pdf" {
				t.Fatal("owner file manifest")
			}
		} else if len(pkg.Files) != 0 {
			t.Fatal("private file leaked", a)
		}
		etag := w.Header().Get("ETag")
		if etag == "" {
			t.Fatal("missing etag")
		}
		if request(a, "GET", base(a)+"/offline-package", "", etag, nil, 304).Body.Len() != 0 {
			t.Fatal("304 body")
		}
	}

	// Personal packing changes invalidate only that traveler's offline package.
	// Preserve the other shared sections and both fellow travelers' cache tags.
	type cachedPackage struct {
		actor, path, etag string
		body              []byte
	}
	cache := func(actor, path string) cachedPackage {
		t.Helper()
		w := request(actor, "GET", path, "", "", nil, 200)
		if w.Header().Get("ETag") == "" {
			t.Fatal("offline cache tag missing", actor)
		}
		return cachedPackage{actor, path, w.Header().Get("ETag"), bytes.Clone(w.Body.Bytes())}
	}
	unchanged := func(v cachedPackage) {
		t.Helper()
		w := request(v.actor, "GET", v.path, "", v.etag, nil, 304)
		if w.Header().Get("ETag") != v.etag || w.Body.Len() != 0 {
			t.Fatal("offline package changed unexpectedly", v.actor)
		}
	}
	beforeFriend := cache("friend", shared+"/offline-package")
	otherPackages := []cachedPackage{
		cache("owner", own+"/offline-package"),
		cache("member", shared+"/offline-package"),
		cache("owner", "/api/feed/travel/me/trips/"+trips["private"]+"/offline-package"),
	}
	var oldPackage travelOfflinePackage
	decode(beforeFriend.body, &oldPackage)
	if len(oldPackage.Packing.Items) != 1 {
		t.Fatal("unexpected personal packing fixture")
	}
	oldItem := oldPackage.Packing.Items[0]
	if oldItem.ID != packIDs["friend1"] {
		t.Fatal("unexpected friend packing item")
	}
	newName := strings.Repeat("旅", 120)
	patch := map[string]any{"name": " " + newName + "　", "packed": !oldItem.Packed}
	itemPath := shared + "/packing/" + oldItem.ID
	var updateAck packingAck
	decode(call("friend", "PUT", itemPath, patch, 200), &updateAck)
	w := request("friend", "GET", beforeFriend.path, "", beforeFriend.etag, nil, 200)
	var updated travelOfflinePackage
	decode(w.Body.Bytes(), &updated)
	want := oldItem
	want.Name, want.Packed = newName, !oldItem.Packed
	if updateAck != (packingAck{Item: want, PackedCount: 1, TotalCount: 1}) || updated.Packing.TotalCount != 1 || len(updated.Packing.Items) != 1 || updated.Packing.Items[0] != want || updated.Packing.PackedCount != 1 || w.Header().Get("ETag") == beforeFriend.etag || w.Header().Get("ETag") == "" {
		t.Fatal("personal packing update mismatch", updated.Packing)
	}
	// Compare every unaffected field directly, not only selected counters.
	previous, current := map[string]json.RawMessage{}, map[string]json.RawMessage{}
	decode(beforeFriend.body, &previous)
	decode(w.Body.Bytes(), &current)
	delete(previous, "packing")
	delete(current, "packing")
	if len(previous) != len(current) {
		t.Fatal("packing update changed offline schema")
	}
	for key, value := range previous {
		if !bytes.Equal(value, current[key]) {
			t.Fatal("packing update changed unrelated offline data", key)
		}
	}
	afterFriend := cachedPackage{"friend", beforeFriend.path, w.Header().Get("ETag"), bytes.Clone(w.Body.Bytes())}
	var packingReplay packingAck
	decode(call("friend", "PUT", itemPath, patch, 200), &packingReplay)
	if packingReplay != updateAck {
		t.Fatal("packing edit replay changed receipt")
	}
	unchanged(afterFriend)
	for _, v := range otherPackages {
		unchanged(v)
	}
	var restoreAck packingAck
	decode(call("friend", "PUT", itemPath, map[string]any{"name": oldItem.Name, "packed": oldItem.Packed}, 200), &restoreAck)
	if restoreAck != (packingAck{Item: oldItem, PackedCount: oldPackage.Packing.PackedCount, TotalCount: oldPackage.Packing.TotalCount}) {
		t.Fatal("packing restore receipt differs from original item")
	}
	restored := request("friend", "GET", beforeFriend.path, "", afterFriend.etag, nil, 200)
	if restored.Header().Get("ETag") != beforeFriend.etag || !bytes.Equal(restored.Body.Bytes(), beforeFriend.body) {
		t.Fatal("restored packing did not restore exact offline package")
	}
	for _, v := range otherPackages {
		unchanged(v)
	}
	// Public passport details may expose the shared trip, never the private one.
	call("owner", "PUT", "/api/feed/travel/me/settings", map[string]string{"visibility": "details"}, 200)
	for _, a := range []string{"friend", "stranger", "member"} {
		var visible struct{ Trips []travelTrip }
		decode(call(a, "GET", "/api/feed/travel/passports/"+names["owner"]+"/trips", nil, 200), &visible)
		if len(visible.Trips) != 1 || visible.Trips[0].ID != trips["shared"] {
			t.Fatal("passport exposed private trip", a, visible)
		}
		checkTrip(visible.Trips[0], tripSpecs[trips["shared"]])
	}
	for _, a := range []string{"blocked", "reverse"} {
		call(a, "GET", "/api/feed/travel/passports/"+names["owner"]+"/trips", nil, 404)
	}
	var history struct{ Items []travelSettlement }
	decode(call("owner", "GET", own+"/settlements", nil, 200), &history)
	if len(history.Items) != 1 || !reflect.DeepEqual(history.Items[0], cancelled) {
		t.Fatal("settlement history lost", history)
	}
	// Old capability must fail after membership revocation. First share the
	// synthetic document, obtain a collaborator link, then revoke the member.
	call("owner", "PUT", own+"/documents/"+docIDs["private"], map[string]any{"kind": "ticket", "name": data.Documents[0].Name, "shared": true}, 200)
	var doc travelDocument
	decode(call("friend", "GET", shared+"/documents/"+docIDs["private"], nil, 200), &doc)
	if doc.Attachment == nil || !bytes.Equal(request("friend", "GET", doc.Attachment.DownloadURL, "", "", nil, 200).Body.Bytes(), pdf) {
		t.Fatal("shared file mismatch")
	}
	call("owner", "DELETE", own+"/members/"+names["friend"], nil, 204)
	request("friend", "GET", doc.Attachment.DownloadURL, "", "", nil, 404)
	for _, suffix := range []string{"/stages", "/packing", "/documents", "/expenses", "/balances", "/offline-package"} {
		call("friend", "GET", shared+suffix, nil, 404)
	}
	checkBalances("owner", data.Balances) // removing access cannot erase debt
	var count int
	for _, c := range []struct {
		query string
		want  int
	}{
		{"SELECT count(*) FROM travel_trips WHERE user_id=$1", 2},
		{"SELECT count(*) FROM travel_trip_stages WHERE user_id=$1", 2},
		{"SELECT count(*) FROM travel_packing_items WHERE trip_owner_id=$1", 4},
		{"SELECT count(*) FROM travel_journal_notes WHERE user_id=$1", 2},
		{"SELECT count(*) FROM travel_documents WHERE user_id=$1", 3},
		{"SELECT count(*) FROM travel_expenses WHERE user_id=$1", 3},
		{"SELECT count(*) FROM travel_expense_shares WHERE user_id=$1", 8},
		{"SELECT count(*) FROM travel_expense_settlements WHERE user_id=$1", 1},
	} {
		if e = db.QueryRow(ctx, c.query, actors["owner"]).Scan(&count); e != nil || count != c.want {
			t.Fatalf("durable rows %s=%d expected %d err=%v", c.query, count, c.want, e)
		}
	}
	call("owner", "DELETE", own+"/documents/"+docIDs["private"], nil, 200)
	mu.Lock()
	remaining := len(objects)
	mu.Unlock()
	if remaining != 0 {
		t.Fatal("fake stored object not removed")
	}
}
