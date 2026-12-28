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
	"sort"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

type importVolumeFixture struct {
	ctx     context.Context
	db      *pgxpool.Pool
	rdb     *redis.Client
	trace   *feedReactionQueryTracer
	handler http.Handler
	user    int64
	token   string
}

func newImportVolumeFixture(t testing.TB) *importVolumeFixture {
	t.Helper()
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") && cfg.ConnConfig.Database != "chatnet_it" {
		t.Fatal("requires disposable test database")
	}
	ctx := context.Background()
	trace := &feedReactionQueryTracer{}
	cfg.ConnConfig.Tracer = trace
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	t.Cleanup(func() { rdb.Close() })
	f := &importVolumeFixture{ctx: ctx, db: db, rdb: rdb, trace: trace}
	name := fmt.Sprintf("import_volume_%d", time.Now().UnixNano())
	if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&f.user); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		if _, err = db.Exec(ctx, "DELETE FROM users WHERE id=$1", f.user); err != nil {
			t.Error(err)
		}
	})
	firstBucket := time.Now().Unix() / 60
	keys := func(end int64) []string {
		var owned []string
		for bucket := firstBucket; bucket <= end; bucket++ {
			owned = append(owned, fmt.Sprintf("chatnet:rate:feed:travel-private-write:%d:%d", bucket, f.user))
		}
		return owned
	}
	if n, err := rdb.Exists(ctx, keys(firstBucket)...).Result(); err != nil || n != 0 {
		t.Fatal("travel import fixture keys occupied", err)
	}
	t.Cleanup(func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		owned := keys(time.Now().Unix() / 60)
		if err := rdb.Del(cleanup, owned...).Err(); err != nil {
			t.Error("travel import fixture cleanup", err)
			return
		}
		if n, err := rdb.Exists(cleanup, owned...).Result(); err != nil || n != 0 {
			t.Error("travel import fixture keys remain", err)
		}
	})
	f.token, err = authx.Sign("travel-import-volume", f.user, name, name)
	if err != nil {
		t.Fatal(err)
	}
	s := &server{db: db, redis: rdb}
	mux := http.NewServeMux()
	mux.HandleFunc("PUT /api/feed/travel/me/import/{id}", s.importTravelLocal)
	f.handler = authx.Middleware("travel-import-volume", mux)
	return f
}
func (f *importVolumeFixture) request(id string, raw []byte) *httptest.ResponseRecorder {
	r := httptest.NewRequest("PUT", "/api/feed/travel/me/import/"+id, strings.NewReader(string(raw)))
	r.Header.Set("Authorization", "Bearer "+f.token)
	w := httptest.NewRecorder()
	f.handler.ServeHTTP(w, r)
	return w
}
func importVolumeInput(notes, codes int) travelImportInput {
	var input travelImportInput
	for i := range notes {
		input.Notes = append(input.Notes, travelImportNote{ID: uuid.NewString(), Content: fmt.Sprintf("Fixture note %d", i)})
	}
	for a := 'A'; a <= 'Z' && len(input.Codes) < codes; a++ {
		for b := 'A'; b <= 'Z' && len(input.Codes) < codes; b++ {
			code := string([]rune{a, b})
			if validTravelWish(code) {
				input.Codes = append(input.Codes, code)
			}
		}
	}
	return input
}
func (f *importVolumeFixture) check(t testing.TB, input travelImportInput) {
	t.Helper()
	rows, err := f.db.Query(f.ctx, "SELECT id::text,note,shared,created_at,updated_at,day::text FROM travel_journal_notes WHERE user_id=$1 ORDER BY created_at DESC", f.user)
	if err != nil {
		t.Fatal(err)
	}
	defer rows.Close()
	index := 0
	var first time.Time
	for rows.Next() {
		var id, note, day string
		var shared bool
		var created, updated time.Time
		if err = rows.Scan(&id, &note, &shared, &created, &updated, &day); err != nil {
			t.Fatal(err)
		}
		if index == 0 {
			first = created
		}
		if index >= len(input.Notes) || id != input.Notes[index].ID || note != input.Notes[index].Content || shared ||
			!updated.Equal(created) || first.Sub(created) != time.Duration(index)*time.Microsecond || day != first.UTC().Format("2006-01-02") {
			t.Fatal("import note order/content/privacy/time mismatch")
		}
		index++
	}
	err = rows.Err()
	rows.Close()
	if err != nil || index != len(input.Notes) {
		t.Fatalf("import note count %d want %d", index, len(input.Notes))
	}
	rows, err = f.db.Query(f.ctx, "SELECT code FROM travel_wishes WHERE user_id=$1 ORDER BY code", f.user)
	if err != nil {
		t.Fatal(err)
	}
	defer rows.Close()
	got := []string{}
	for rows.Next() {
		var code string
		if err = rows.Scan(&code); err != nil {
			t.Fatal(err)
		}
		got = append(got, code)
	}
	err = rows.Err()
	rows.Close()
	want := append([]string(nil), input.Codes...)
	sort.Strings(want)
	if err != nil || len(got) != len(want) {
		t.Fatal("wish count mismatch")
	}
	for i := range want {
		if got[i] != want[i] {
			t.Fatal("wish mismatch")
		}
	}
}
func (f *importVolumeFixture) clear(t testing.TB) {
	t.Helper()
	for _, q := range []string{"DELETE FROM travel_journal_notes WHERE user_id=$1", "DELETE FROM travel_wishes WHERE user_id=$1", "DELETE FROM travel_import_receipts WHERE user_id=$1"} {
		if _, err := f.db.Exec(f.ctx, q, f.user); err != nil {
			t.Fatal(err)
		}
	}
	if err := f.rdb.Del(f.ctx, fmt.Sprintf("chatnet:rate:feed:travel-private-write:%d:%d", time.Now().Unix()/60, f.user)).Err(); err != nil {
		t.Fatal(err)
	}
}

func TestTravelImportVolumeAtomicIntegration(t *testing.T) {
	f := newImportVolumeFixture(t)
	input := importVolumeInput(100, 200)
	if len(input.Codes) != 200 {
		t.Fatal("fixture wish code count")
	}
	raw, _ := json.Marshal(input)
	id := uuid.NewString()
	const secret = "travel-import-volume"
	ctx, stop := context.WithTimeout(f.ctx, 60*time.Second)
	defer stop()
	var peer int64
	var ownerName string
	peerName := "import_peer_" + uuid.NewString()
	if e := f.db.QueryRow(ctx, "SELECT username FROM users WHERE id=$1", f.user).Scan(&ownerName); e != nil {
		t.Fatal(e)
	}
	if e := f.db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", peerName+"@example.invalid", peerName).Scan(&peer); e != nil {
		t.Fatal(e)
	}
	t.Cleanup(func() {
		if _, e := f.db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", peer); e != nil {
			t.Error(e)
		}
	})
	var keys []string
	startBucket := time.Now().Unix() / 60
	t.Cleanup(func() {
		c, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		for bucket := startBucket; bucket <= time.Now().Unix()/60; bucket++ {
			for _, uid := range []int64{f.user, peer} {
				for _, scope := range []string{"travel-private-read", "travel-private-write"} {
					keys = append(keys, fmt.Sprintf("chatnet:rate:feed:%s:%d:%d", scope, bucket, uid))
				}
			}
		}
		if len(keys) > 0 {
			if e := f.rdb.Del(c, keys...).Err(); e != nil {
				t.Error(e)
			}
		}
	})
	device := func(uid int64, name string) string {
		t.Helper()
		sid := uuid.NewString()
		sessionKeys := []string{fmt.Sprintf("chatnet:auth:session:active:%d:%s", uid, sid), fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", uid, sid)}
		if n, e := f.rdb.Exists(ctx, sessionKeys...).Result(); e != nil || n != 0 {
			t.Fatalf("fixture cache collision %d: %v", n, e)
		}
		keys = append(keys, sessionKeys...)
		if _, e := f.db.Exec(ctx, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", name+sid, uid, sid); e != nil {
			t.Fatal(e)
		}
		token, e := authx.Sign(secret, uid, name, name, sid)
		if e != nil {
			t.Fatal(e)
		}
		return token
	}
	tokens := []string{device(f.user, ownerName), device(f.user, ownerName), device(peer, peerName)}
	s := &server{db: f.db, redis: f.rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	const base = "/api/feed/travel/me"
	mux.HandleFunc("PUT "+base+"/import/{id}", s.importTravelLocal)
	mux.HandleFunc("GET "+base+"/notes", s.listTravelNotes)
	mux.HandleFunc("GET "+base+"/notes/{id}", s.getTravelNote)
	mux.HandleFunc("PUT "+base+"/notes/{id}", s.putTravelNote)
	mux.HandleFunc("DELETE "+base+"/notes/{id}", s.deleteTravelNote)
	mux.HandleFunc("GET "+base+"/wishes", s.listTravelWishes)
	mux.HandleFunc("DELETE "+base+"/wishes/{code}", s.changeTravelWish)
	handler := authx.CachedSessionMiddleware(secret, f.db, f.rdb, mux)
	req := func(actor int, method, path string, body []byte, status int) *httptest.ResponseRecorder {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(string(body))).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("actor %d %s %s status %d want %d: %s", actor, method, path, w.Code, status, w.Body.String())
		}
		return w
	}
	importPath := base + "/import/" + id
	peerInput := travelImportInput{Notes: []travelImportNote{{ID: input.Notes[0].ID, Content: "Independent peer note 旅"}}, Codes: []string{input.Codes[0]}}
	peerRaw, _ := json.Marshal(peerInput)
	req(2, "PUT", importPath, peerRaw, 204)
	sub := f.rdb.Subscribe(ctx, authx.UserChannel(f.user), authx.UserChannel(peer))
	defer sub.Close()
	for range 2 {
		if _, e := sub.Receive(ctx); e != nil {
			t.Fatal(e)
		}
	}
	events := func(scope string) {
		t.Helper()
		marker := "travel-import-fixture-" + uuid.NewString()
		channel := authx.UserChannel(f.user)
		wait, cancel := context.WithTimeout(ctx, 3*time.Second)
		defer cancel()
		if n, e := f.rdb.Publish(wait, channel, marker).Result(); e != nil || n != 1 {
			t.Fatalf("import marker subscribers %d: %v", n, e)
		}
		seen := 0
		for {
			m, e := sub.ReceiveMessage(wait)
			if e != nil {
				t.Fatal(e)
			}
			if m.Channel == channel && m.Payload == marker {
				break
			}
			if scope == "" || m.Channel != channel || m.Payload != fmt.Sprintf(`{"type":"travel.updated","conversationId":0,"travelScope":%q}`, scope) {
				t.Fatalf("unexpected import event %v", m)
			}
			seen++
		}
		want := 0
		if scope != "" {
			want = 1
		}
		if seen != want {
			t.Fatalf("import event count %d want %d", seen, want)
		}
	}
	snapshot := func(uid int64) string {
		t.Helper()
		var data string
		if e := f.db.QueryRow(ctx, `SELECT jsonb_build_object(
 'notes',(SELECT jsonb_agg(to_jsonb(n) ORDER BY n.id) FROM travel_journal_notes n WHERE n.user_id=$1),
 'wishes',(SELECT jsonb_agg(to_jsonb(w) ORDER BY w.code) FROM travel_wishes w WHERE w.user_id=$1),
 'receipts',(SELECT jsonb_agg(to_jsonb(r) ORDER BY r.id) FROM travel_import_receipts r WHERE r.user_id=$1))::text`, uid).Scan(&data); e != nil {
			t.Fatal(e)
		}
		return data
	}
	views := func() []string {
		t.Helper()
		var out []string
		for actor := range tokens {
			out = append(out, req(actor, "GET", base+"/notes?limit=100", nil, 200).Body.String(), req(actor, "GET", base+"/wishes", nil, 200).Body.String())
		}
		if out[0] != out[2] || out[1] != out[3] {
			t.Fatal("owner devices differ")
		}
		return out
	}
	peerBefore := snapshot(peer)
	// A conflict in the middle must roll back earlier inserts, all wishes
	// and its receipt, so the same import can safely be retried.
	conflict := input.Notes[50].ID
	if _, err := f.db.Exec(f.ctx, "INSERT INTO travel_journal_notes(user_id,id,day,note,shared) VALUES($1,$2::uuid,CURRENT_DATE,'preexisting',false)", f.user, conflict); err != nil {
		t.Fatal(err)
	}
	w := req(0, "PUT", importPath, raw, 409)
	if w.Code != 409 || !strings.Contains(w.Body.String(), "travel note id conflict") {
		t.Fatalf("conflict status %d", w.Code)
	}
	var n, wishes, receipts int
	if err := f.db.QueryRow(f.ctx, "SELECT (SELECT count(*) FROM travel_journal_notes WHERE user_id=$1),(SELECT count(*) FROM travel_wishes WHERE user_id=$1),(SELECT count(*) FROM travel_import_receipts WHERE user_id=$1)", f.user).Scan(&n, &wishes, &receipts); err != nil || n != 1 || wishes != 0 || receipts != 0 {
		t.Fatalf("partial import %d/%d/%d %v", n, wishes, receipts, err)
	}
	if _, err := f.db.Exec(f.ctx, "DELETE FROM travel_journal_notes WHERE user_id=$1 AND id=$2::uuid", f.user, conflict); err != nil {
		t.Fatal(err)
	}
	// Existing wish insertion is idempotent.
	if _, err := f.db.Exec(f.ctx, "INSERT INTO travel_wishes(user_id,code) VALUES($1,$2)", f.user, input.Codes[0]); err != nil {
		t.Fatal(err)
	}
	events("")
	before, beforeViews := snapshot(f.user), views() // Warm both genuine owner session caches.
	ident := fmt.Sprintf("travel_import_commit_fixture_%d", f.user)
	if _, e := f.db.Exec(ctx, "CREATE FUNCTION "+ident+"() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture import commit fault'; END $$"); e != nil {
		t.Fatal(e)
	}
	defer func() {
		if _, e := f.db.Exec(context.Background(), "DROP FUNCTION "+ident+"()"); e != nil {
			t.Error(e)
		}
	}()
	if _, e := f.db.Exec(ctx, fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER INSERT ON travel_wishes DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.user_id=%d AND NEW.code='%s') EXECUTE FUNCTION %s()", ident, f.user, input.Codes[len(input.Codes)-1], ident)); e != nil {
		t.Fatal(e)
	}
	func() {
		defer func() {
			if _, e := f.db.Exec(context.Background(), "DROP TRIGGER "+ident+" ON travel_wishes"); e != nil {
				t.Error(e)
			}
		}()
		req(0, "PUT", importPath, raw, 503)
		if snapshot(f.user) != before || snapshot(peer) != peerBefore || !slices.Equal(views(), beforeViews) {
			t.Fatal("import commit failure changed rows or device views")
		}
		events("")
	}()
	f.trace.queries.Store(0)
	req(1, "PUT", importPath, raw, 204)
	if q := f.trace.queries.Load(); q > 5 {
		t.Fatalf("import used %d SQL executions, want at most 5", q)
	}
	events(travelScopePrivate)
	f.check(t, input)
	committed := snapshot(f.user)
	committedViews := views()
	req(0, "PUT", importPath, raw, 204)
	events("")
	f.check(t, input)
	if snapshot(f.user) != committed || snapshot(peer) != peerBefore || !slices.Equal(views(), committedViews) {
		t.Fatal("import replay changed prior rows or views")
	}
	input.Notes[0].Content = "changed request"
	changed, _ := json.Marshal(input)
	req(0, "PUT", importPath, changed, 409)
	events("")
	if snapshot(f.user) != committed {
		t.Fatal("modified request changed receipt or rows")
	}
	var edited, deleted privateTravelNote
	notePath := func(i int) string { return base + "/notes/" + input.Notes[i].ID }
	if json.Unmarshal(req(1, "GET", notePath(0), nil, 200).Body.Bytes(), &edited) != nil || json.Unmarshal(req(1, "GET", notePath(1), nil, 200).Body.Bytes(), &deleted) != nil {
		t.Fatal("imported version unavailable")
	}
	version := func(v privateTravelNote) string {
		return "?version=" + url.QueryEscape(v.UpdatedAt.UTC().Format(time.RFC3339Nano))
	}
	req(1, "PUT", notePath(0)+version(edited), []byte(`{"content":"Updated offline 旅"}`), 200)
	events(travelScopeJournal)
	req(1, "DELETE", notePath(1)+version(deleted), nil, 204)
	events(travelScopeJournal)
	req(1, "DELETE", base+"/wishes/"+input.Codes[0], nil, 204)
	events(travelScopeWishes)
	afterChanges, afterViews := snapshot(f.user), views()
	req(0, "PUT", importPath, raw, 204)
	events("")
	if snapshot(f.user) != afterChanges || snapshot(peer) != peerBefore || !slices.Equal(views(), afterViews) {
		t.Fatal("delayed import retry resurrected or overwrote data")
	}
	var final, foreign privateTravelNote
	if json.Unmarshal(req(0, "GET", notePath(0), nil, 200).Body.Bytes(), &final) != nil || final.Content != "Updated offline 旅" {
		t.Fatal("edit lost")
	}
	req(0, "GET", notePath(1), nil, 404)
	if json.Unmarshal(req(2, "GET", notePath(0), nil, 200).Body.Bytes(), &foreign) != nil || foreign.Content != peerInput.Notes[0].Content {
		t.Fatal("peer note overwritten")
	}
	req(2, "GET", notePath(1), nil, 404)
	var remaining, rc int
	if e := f.db.QueryRow(ctx, "SELECT (SELECT count(*) FROM travel_wishes WHERE user_id=$1 AND code=$2),(SELECT count(*) FROM travel_import_receipts WHERE user_id=$1)", f.user, input.Codes[0]).Scan(&remaining, &rc); e != nil || remaining != 0 || rc != 1 {
		t.Fatal("wish or receipt changed", remaining, rc, e)
	}
}

func TestTravelImportVolumeSingleCategoryIntegration(t *testing.T) {
	f := newImportVolumeFixture(t)
	for _, tc := range []struct {
		name         string
		notes, codes int
	}{
		{"notes_only", 100, 0},
		{"wishes_only", 0, 200},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f.clear(t)
			input := importVolumeInput(tc.notes, tc.codes)
			raw, _ := json.Marshal(input)
			id := uuid.NewString()
			f.trace.queries.Store(0)
			if w := f.request(id, raw); w.Code != 204 {
				t.Fatalf("import status %d", w.Code)
			}
			if q := f.trace.queries.Load(); q > 4 {
				t.Fatalf("single category used %d SQL executions, want at most 4", q)
			}
			f.check(t, input)
			if w := f.request(id, raw); w.Code != 204 {
				t.Fatalf("replay status %d", w.Code)
			}
			f.check(t, input)
		})
	}
}

func TestTravelImportVolumeConcurrentReceiptIntegration(t *testing.T) {
	f := newImportVolumeFixture(t)
	input := importVolumeInput(100, 200)
	raw, _ := json.Marshal(input)
	id := uuid.NewString()
	start := make(chan struct{})
	results := make(chan int, 2)
	for range 2 {
		go func() {
			<-start
			results <- f.request(id, raw).Code
		}()
	}
	close(start)
	for range 2 {
		if code := <-results; code != 204 {
			t.Errorf("parallel identical import status %d", code)
		}
	}
	f.check(t, input)
	var receipts int
	if err := f.db.QueryRow(f.ctx, "SELECT count(*) FROM travel_import_receipts WHERE user_id=$1", f.user).Scan(&receipts); err != nil || receipts != 1 {
		t.Fatalf("receipt count %d, err %v", receipts, err)
	}
}

func BenchmarkTravelImportVolume(b *testing.B) {
	for _, tc := range []struct{ notes, codes int }{{1, 1}, {50, 50}, {100, 200}} {
		b.Run(fmt.Sprintf("notes%d_codes%d", tc.notes, tc.codes), func(b *testing.B) {
			f := newImportVolumeFixture(b)
			lat := make([]int64, b.N)
			var queries int64
			b.ReportAllocs()
			b.ResetTimer()
			for i := range lat {
				b.StopTimer()
				f.clear(b)
				input := importVolumeInput(tc.notes, tc.codes)
				raw, _ := json.Marshal(input)
				id := uuid.NewString()
				f.trace.queries.Store(0)
				b.StartTimer()
				start := time.Now()
				w := f.request(id, raw)
				lat[i] = time.Since(start).Nanoseconds()
				b.StopTimer()
				queries += f.trace.queries.Load()
				if w.Code != 204 {
					b.Fatalf("import status %d", w.Code)
				}
				f.check(b, input)
				b.StartTimer()
			}
			b.StopTimer()
			sort.Slice(lat, func(i, j int) bool { return lat[i] < lat[j] })
			b.ReportMetric(float64(queries)/float64(b.N), "sql/op")
			b.ReportMetric(float64(lat[(len(lat)*95+99)/100-1]), "p95-ns")
		})
	}
}
