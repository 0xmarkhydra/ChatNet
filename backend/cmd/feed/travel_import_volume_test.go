package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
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
	// A conflict in the middle must roll back earlier inserts, all wishes
	// and its receipt, so the same import can safely be retried.
	conflict := input.Notes[50].ID
	if _, err := f.db.Exec(f.ctx, "INSERT INTO travel_journal_notes(user_id,id,day,note,shared) VALUES($1,$2::uuid,CURRENT_DATE,'preexisting',false)", f.user, conflict); err != nil {
		t.Fatal(err)
	}
	w := f.request(id, raw)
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
	f.trace.queries.Store(0)
	if w = f.request(id, raw); w.Code != 204 {
		t.Fatalf("import status %d", w.Code)
	}
	if q := f.trace.queries.Load(); q > 5 {
		t.Fatalf("import used %d SQL executions, want at most 5", q)
	}
	f.check(t, input)
	if w = f.request(id, raw); w.Code != 204 {
		t.Fatal("identical import not replayable")
	}
	f.check(t, input)
	input.Notes[0].Content = "changed request"
	changed, _ := json.Marshal(input)
	if w = f.request(id, changed); w.Code != 409 {
		t.Fatal("receipt accepted changed payload")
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
