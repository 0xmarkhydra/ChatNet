package main

import (
	"context"
	"encoding/base64"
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
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

type myTripVolumeTrace struct {
	feedReactionQueryTracer
	sql  string
	args []any
}

func (t *myTripVolumeTrace) TraceQueryStart(ctx context.Context, c *pgx.Conn, data pgx.TraceQueryStartData) context.Context {
	// Only this fixture's synchronous handler issues the trip-list query.
	if strings.HasPrefix(data.SQL, "WITH visible AS") {
		t.sql = data.SQL
		t.args = append([]any(nil), data.Args...)
	}
	return t.feedReactionQueryTracer.TraceQueryStart(ctx, c, data)
}

type myTripVolumeFixture struct {
	ctx     context.Context
	db      *pgxpool.Pool
	rdb     *redis.Client
	trace   *myTripVolumeTrace
	handler http.Handler
	token   string
	ids     []int64
	names   []string
	model   []myTravelTrip
}

func newMyTripVolumeFixture(t testing.TB, visible, unrelated int) *myTripVolumeFixture {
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
	trace := &myTripVolumeTrace{}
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
	f := &myTripVolumeFixture{ctx: ctx, db: db, rdb: rdb, trace: trace}
	prefix := fmt.Sprintf("mytrip_vol_%d", time.Now().UnixNano())
	t.Cleanup(func() {
		// Remove only users created by this fixture; all children cascade.
		if len(f.ids) > 0 {
			f.exec(t, "DELETE FROM users WHERE id=ANY($1::bigint[])", f.ids)
		}
	})
	// viewer, accepted owner, pending owner, two blocked owners, additional member.
	for i := range 6 {
		name := fmt.Sprintf("%s_%d", prefix, i)
		var id int64
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&id); err != nil {
			t.Fatal(err)
		}
		f.ids = append(f.ids, id)
		f.names = append(f.names, name)
	}
	firstBucket := time.Now().Unix() / 60
	rateKeys := func(end int64) []string {
		var keys []string
		for bucket := firstBucket; bucket <= end; bucket++ {
			keys = append(keys, fmt.Sprintf("chatnet:rate:feed:travel-trips-list:%d:%d", bucket, f.ids[0]))
		}
		return keys
	}
	if n, e := rdb.Exists(ctx, rateKeys(firstBucket)...).Result(); e != nil || n != 0 {
		t.Fatal("my trip volume fixture keys occupied", e)
	}
	t.Cleanup(func() {
		clean, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		keys := rateKeys(time.Now().Unix() / 60)
		if e := rdb.Del(clean, keys...).Err(); e != nil {
			t.Error("my trip volume fixture cleanup", e)
			return
		}
		if n, e := rdb.Exists(clean, keys...).Result(); e != nil || n != 0 {
			t.Error("my trip volume fixture keys remain", e)
		}
	})
	f.token, err = authx.Sign("mytrip-volume", f.ids[0], f.names[0], f.names[0])
	if err != nil {
		t.Fatal(err)
	}
	s := &server{db: db, redis: rdb}
	mux := http.NewServeMux()
	mux.HandleFunc("GET /api/feed/travel/me/trips", s.listMyTravelTrips)
	f.handler = authx.Middleware("mytrip-volume", mux)
	// Shared UUIDs across two owners and repeated dates deliberately exercise cursor ties.
	today := time.Now().UTC().Truncate(24 * time.Hour)
	var tripIDs, starts, ends, titles, dests []string
	var owners []int64
	for i := range visible {
		owner := i % 2
		if owner == 0 {
			tripIDs = append(tripIDs, uuid.NewString())
		} else {
			tripIDs = append(tripIDs, tripIDs[i-1])
		}
		offset := (i/2)%7 - 3
		start, end := today.AddDate(0, 0, offset).Format("2006-01-02"), today.AddDate(0, 0, offset+1).Format("2006-01-02")
		group := "current"
		if offset > 0 {
			group = "upcoming"
		} else if offset+1 < 0 {
			group = "past"
		}
		if i%19 == 0 || i%19 == 1 {
			start, end, group = "-infinity", "-infinity", "undated"
		}
		title, dest := fmt.Sprintf("trip %d", i), fmt.Sprintf("place %d", i)
		owners = append(owners, f.ids[owner])
		starts = append(starts, start)
		ends = append(ends, end)
		titles = append(titles, title)
		dests = append(dests, dest)
		item := myTravelTrip{ID: tripIDs[i], Title: title, Destination: dest, OwnerID: f.ids[owner], OwnerUsername: f.names[owner], OwnerDisplayName: f.names[owner], IsOwner: owner == 0, CanEdit: owner == 0 || i%4 == 1, MemberCount: 1, TimeGroup: group}
		if owner == 1 {
			item.MemberCount++
		}
		if i%5 == 0 {
			item.MemberCount++
		}
		if group != "undated" {
			sd, ed := start, end
			item.StartDate = &sd
			item.EndDate = &ed
		}
		f.model = append(f.model, item)
	}
	f.exec(t, `INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date)
SELECT v.owner,v.id::uuid,v.title,v.dest,v.start::date,v.finish::date FROM unnest($1::bigint[],$2::text[],$3::text[],$4::text[],$5::text[],$6::text[]) AS v(owner,id,title,dest,start,finish)`, owners, tripIDs, titles, dests, starts, ends)
	var memberOwners, memberIDs []int64
	var memberTrips []string
	var editors []bool
	for i, trip := range tripIDs {
		if i%2 == 1 {
			memberOwners = append(memberOwners, owners[i])
			memberTrips = append(memberTrips, trip)
			memberIDs = append(memberIDs, f.ids[0])
			editors = append(editors, i%4 == 1)
		}
		if i%5 == 0 {
			memberOwners = append(memberOwners, owners[i])
			memberTrips = append(memberTrips, trip)
			memberIDs = append(memberIDs, f.ids[5])
			editors = append(editors, false)
		}
	}
	f.exec(t, `INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted,can_edit_stages)
 SELECT v.owner,v.id::uuid,v.member,true,v.editor FROM unnest($1::bigint[],$2::text[],$3::bigint[],$4::bool[]) AS v(owner,id,member,editor)`, memberOwners, memberTrips, memberIDs, editors)
	for i := 2; i <= 4; i++ {
		id := uuid.NewString()
		f.exec(t, "INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2::uuid,'excluded','fixture',CURRENT_DATE,CURRENT_DATE)", f.ids[i], id)
		f.exec(t, "INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted,can_edit_stages) VALUES($1,$2::uuid,$3,$4,true)", f.ids[i], id, f.ids[0], i != 2)
	}
	f.exec(t, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2),($3,$1)", f.ids[0], f.ids[3], f.ids[4])
	if unrelated > 0 {
		rows, err := db.Query(ctx, `INSERT INTO users(email,username,password_hash,display_name)
 SELECT $1||'_bg_'||g||'@example.invalid',$1||'_bg_'||g,'!','unrelated fixture' FROM generate_series(1,100) g RETURNING id`, prefix)
		if err != nil {
			t.Fatal(err)
		}
		bg := []int64{}
		for rows.Next() {
			var id int64
			if err = rows.Scan(&id); err != nil {
				rows.Close()
				t.Fatal(err)
			}
			bg = append(bg, id)
			f.ids = append(f.ids, id)
		}
		err = rows.Err()
		rows.Close()
		if err != nil {
			t.Fatal(err)
		}
		f.exec(t, `INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date)
SELECT u,md5(u::text||':'||g::text)::uuid,'unrelated','fixture',CURRENT_DATE-(g%30),CURRENT_DATE+(g%30)
FROM unnest($1::bigint[]) AS v(u) CROSS JOIN generate_series(1,$2::int) g`, bg, unrelated/100)
	}
	f.exec(t, "ANALYZE travel_trips")
	f.exec(t, "ANALYZE travel_trip_members")
	f.exec(t, "ANALYZE users")
	sort.Slice(f.model, func(i, j int) bool {
		a, b := f.model[i], f.model[j]
		if a.StartDate == nil && b.StartDate != nil {
			return false
		}
		if a.StartDate != nil && b.StartDate == nil {
			return true
		}
		if a.StartDate != nil && b.StartDate != nil && *a.StartDate != *b.StartDate {
			return *a.StartDate > *b.StartDate
		}
		if a.ID != b.ID {
			return a.ID > b.ID
		}
		return a.OwnerID > b.OwnerID
	})
	return f
}
func (f *myTripVolumeFixture) exec(t testing.TB, q string, args ...any) {
	t.Helper()
	if _, err := f.db.Exec(f.ctx, q, args...); err != nil {
		t.Fatal(err)
	}
}

type myTripVolumePage struct {
	Trips      []myTravelTrip
	NextCursor *string
}

func (f *myTripVolumeFixture) request(path string) *httptest.ResponseRecorder {
	r := httptest.NewRequest("GET", "/api/feed/travel/me/trips"+path, nil)
	r.Header.Set("Authorization", "Bearer "+f.token)
	w := httptest.NewRecorder()
	f.handler.ServeHTTP(w, r)
	return w
}
func (f *myTripVolumeFixture) check(t testing.TB, w *httptest.ResponseRecorder, offset, limit int) myTripVolumePage {
	t.Helper()
	if w.Code != 200 {
		t.Fatalf("trip list %d %s", w.Code, w.Body.String())
	}
	var got myTripVolumePage
	if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil {
		t.Fatal(err)
	}
	end := min(offset+limit, len(f.model))
	want := f.model[offset:end]
	a, _ := json.Marshal(got.Trips)
	b, _ := json.Marshal(want)
	if string(a) != string(b) {
		t.Fatalf("trip model mismatch offset=%d got=%s want=%s", offset, a, b)
	}
	if end < len(f.model) {
		last := want[len(want)-1]
		day := "-infinity"
		if last.StartDate != nil {
			day = *last.StartDate
		}
		c := base64.RawURLEncoding.EncodeToString([]byte(fmt.Sprintf("%s|%s|%d", day, last.ID, last.OwnerID)))
		if got.NextCursor == nil || *got.NextCursor != c {
			t.Fatal("wrong next cursor")
		}
	} else if got.NextCursor != nil {
		t.Fatal("unexpected next cursor")
	}
	return got
}
func (f *myTripVolumeFixture) clearRate(t testing.TB) {
	t.Helper()
	if err := f.rdb.Del(f.ctx, fmt.Sprintf("chatnet:rate:feed:travel-trips-list:%d:%d", time.Now().Unix()/60, f.ids[0])).Err(); err != nil {
		t.Fatal(err)
	}
}
func (f *myTripVolumeFixture) explain(t testing.TB) {
	t.Helper()
	var raw []byte
	if f.trace.sql == "" {
		t.Fatal("missing captured trip SQL")
	}
	if err := f.db.QueryRow(f.ctx, "EXPLAIN (ANALYZE,BUFFERS,FORMAT JSON) "+f.trace.sql, f.trace.args...).Scan(&raw); err != nil {
		t.Fatal(err)
	}
	var plans []struct {
		Plan struct {
			SharedHit  int64 `json:"Shared Hit Blocks"`
			SharedRead int64 `json:"Shared Read Blocks"`
		}
		Execution float64 `json:"Execution Time"`
	}
	if err := json.Unmarshal(raw, &plans); err != nil || len(plans) != 1 {
		t.Fatalf("invalid explain %v", err)
	}
	t.Logf("EXPLAIN shared_hit=%d shared_read=%d execution_ms=%.3f", plans[0].Plan.SharedHit, plans[0].Plan.SharedRead, plans[0].Execution)
}
func TestMyTravelTripsVolumeModelIntegration(t *testing.T) {
	f := newMyTripVolumeFixture(t, 110, 0)
	pages, compared, wantPages := 0, 0, 0
	for limit := 1; limit <= 100; limit++ {
		wantPages += (len(f.model) + limit - 1) / limit
		path := fmt.Sprintf("?limit=%d", limit)
		for offset := 0; offset < len(f.model); offset += limit {
			// The model test is independent of the rate-limit test. Reset
			// before exhausting the real 60-request window, not per page.
			if pages%50 == 0 {
				f.clearRate(t)
			}
			page := f.check(t, f.request(path), offset, limit)
			pages++
			compared += len(page.Trips)
			if page.NextCursor == nil {
				break
			}
			path = fmt.Sprintf("?limit=%d&after=%s", limit, *page.NextCursor)
		}
	}
	if pages != wantPages || compared != 100*len(f.model) {
		t.Fatalf("model pages=%d want=%d comparisons=%d want=%d", pages, wantPages, compared, 100*len(f.model))
	}
	t.Logf("independent page comparisons=%d row comparisons=%d", pages, compared)
}
func BenchmarkMyTravelTripsVolume(b *testing.B) {
	for _, tc := range []struct{ visible, unrelated int }{{20, 0}, {50, 50000}, {50, 100000}, {1000, 0}, {5000, 0}} {
		b.Run(fmt.Sprintf("visible%d_unrelated%d", tc.visible, tc.unrelated), func(b *testing.B) {
			f := newMyTripVolumeFixture(b, tc.visible, tc.unrelated)
			f.check(b, f.request("?limit=20"), 0, 20)
			f.explain(b)
			lat := make([]int64, b.N)
			b.ReportAllocs()
			b.ResetTimer()
			for i := range lat {
				b.StopTimer()
				f.clearRate(b)
				b.StartTimer()
				start := time.Now()
				w := f.request("?limit=20")
				lat[i] = time.Since(start).Nanoseconds()
				b.StopTimer()
				f.check(b, w, 0, 20)
				b.StartTimer()
			}
			b.StopTimer()
			sort.Slice(lat, func(i, j int) bool { return lat[i] < lat[j] })
			b.ReportMetric(float64(lat[(len(lat)*95+99)/100-1]), "p95-ns")
		})
	}
}
