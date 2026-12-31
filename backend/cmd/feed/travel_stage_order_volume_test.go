package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"slices"
	"sort"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/redis/go-redis/v9"
)

type stageOrderItem struct {
	ID       string `json:"id"`
	Version  int64  `json:"version"`
	Position int    `json:"position"`
}

type stageOrderFixture struct {
	*importVolumeFixture
	trip   string
	member int64
	ids    []string
	days   int
}

func newStageOrderFixture(t testing.TB, n, days int) *stageOrderFixture {
	t.Helper()
	base := newImportVolumeFixture(t)
	f := &stageOrderFixture{importVolumeFixture: base, trip: uuid.NewString(), days: days}
	f.ownStageRate(t, f.user)
	s := &server{db: f.db, redis: f.rdb}
	mux := http.NewServeMux()
	mux.HandleFunc("PUT /api/feed/travel/me/trips/{id}/stages/order", s.reorderTravelStages)
	f.handler = authx.Middleware("travel-import-volume", mux)
	f.exec(t, "INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2::uuid,'fixture','fixture','2026-12-01','2026-12-31')", f.user, f.trip)
	t.Cleanup(func() {
		f.exec(t, "DELETE FROM travel_trips WHERE user_id=$1 AND id=$2::uuid", f.user, f.trip)
		if f.member != 0 {
			f.exec(t, "DELETE FROM users WHERE id=$1", f.member)
		}
	})
	for i := range n {
		id := uuid.NewString()
		f.ids = append(f.ids, id)
		f.exec(t, `INSERT INTO travel_trip_stages(user_id,trip_id,id,day,note,position,version,starts_at,name,done,updated_by,updated_at)
VALUES($1,$2::uuid,$3::uuid,'2026-12-01'::date+$4::int,$5,$6,1,'08:30','fixture stage',true,$1,'2026-12-01T00:00:00Z')`, f.user, f.trip, id, i%days, fmt.Sprintf("note %d", i), i)
	}
	return f
}

func (f *stageOrderFixture) exec(t testing.TB, q string, args ...any) {
	t.Helper()
	if _, err := f.db.Exec(f.ctx, q, args...); err != nil {
		t.Fatal(err)
	}
}
func (f *stageOrderFixture) addMember(t testing.TB) {
	t.Helper()
	name := fmt.Sprintf("order_member_%d", time.Now().UnixNano())
	if err := f.db.QueryRow(f.ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&f.member); err != nil {
		t.Fatal(err)
	}
	f.ownStageRate(t, f.member)
	f.exec(t, "INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) VALUES($1,$2::uuid,$3,TRUE)", f.user, f.trip, f.member)
}

// Only clean the fixture actor's own stage-write buckets after all requests.
// The real rate checks stay active for the full scenario.
func (f *stageOrderFixture) ownStageRate(t testing.TB, uid int64) {
	t.Helper()
	keys := func(start, end int64) []string {
		var result []string
		for b := start; b <= end; b++ {
			result = append(result, fmt.Sprintf("chatnet:rate:feed:travel-stage-write:%d:%d", b, uid))
		}
		return result
	}
	start := time.Now().Unix() / 60
	if n, err := f.rdb.Exists(f.ctx, keys(start, start)...).Result(); err != nil || n != 0 {
		t.Fatal("stage order fixture rate keys occupied", err)
	}
	t.Cleanup(func() {
		ctx, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		owned := keys(start, time.Now().Unix()/60)
		if err := f.rdb.Del(ctx, owned...).Err(); err != nil {
			t.Error(err)
			return
		}
		if n, err := f.rdb.Exists(ctx, owned...).Result(); err != nil || n != 0 {
			t.Error("stage order fixture rate keys remain", err)
		}
	})
}

func (f *stageOrderFixture) items(change bool) []stageOrderItem {
	items := make([]stageOrderItem, len(f.ids))
	for i, id := range f.ids {
		pos := i
		if change {
			pos += 1000
		}
		items[i] = stageOrderItem{ID: id, Version: 1, Position: pos}
	}
	return items
}
func (f *stageOrderFixture) order(items []stageOrderItem) *httptest.ResponseRecorder {
	raw, _ := json.Marshal(map[string]any{"items": items})
	r := httptest.NewRequest("PUT", "/api/feed/travel/me/trips/"+f.trip+"/stages/order", strings.NewReader(string(raw)))
	r.Header.Set("Authorization", "Bearer "+f.token)
	w := httptest.NewRecorder()
	f.handler.ServeHTTP(w, r)
	return w
}

func (f *stageOrderFixture) check(t testing.TB, changed bool) {
	t.Helper()
	f.checkModel(t, func(int) bool { return changed })
}

func (f *stageOrderFixture) checkModel(t testing.TB, changedIndex func(int) bool) {
	t.Helper()
	rows, err := f.db.Query(f.ctx, `SELECT id::text,day::text,note,position,version,to_char(starts_at,'HH24:MI'),name,done,updated_by,updated_at,deleted_at IS NOT NULL
FROM travel_trip_stages WHERE user_id=$1 AND trip_id=$2::uuid`, f.user, f.trip)
	if err != nil {
		t.Fatal(err)
	}
	defer rows.Close()
	index := map[string]int{}
	for i, id := range f.ids {
		index[id] = i
	}
	count := 0
	var first time.Time
	original := time.Date(2026, 12, 1, 0, 0, 0, 0, time.UTC)
	for rows.Next() {
		var id, day, note, starts, name string
		var pos int
		var version, actor int64
		var at time.Time
		var done, deleted bool
		if err = rows.Scan(&id, &day, &note, &pos, &version, &starts, &name, &done, &actor, &at, &deleted); err != nil {
			t.Fatal(err)
		}
		i, ok := index[id]
		changed := changedIndex(i)
		wantPos, wantVersion := i, int64(1)
		if changed {
			wantPos += 1000
			wantVersion++
		}
		if !ok || pos != wantPos || version != wantVersion || actor != f.user || deleted || !done || starts != "08:30" || name != "fixture stage" || note != fmt.Sprintf("note %d", i) || day != fmt.Sprintf("2026-12-%02d", i%f.days+1) {
			t.Fatalf("stage model mismatch at %d: pos=%d version=%d", i, pos, version)
		}
		if changed {
			if first.IsZero() {
				first = at
			}
			if !first.Equal(at) || !at.After(original) {
				t.Fatal("changed stages must share a fresh transaction timestamp")
			}
		} else if !at.Equal(original) {
			t.Fatal("unmodified timestamp changed")
		}
		delete(index, id)
		count++
	}
	if err = rows.Err(); err != nil || count != len(f.ids) {
		t.Fatalf("stage count %d err=%v", count, err)
	}
}
func (f *stageOrderFixture) reset(t testing.TB) {
	t.Helper()
	f.exec(t, `UPDATE travel_trip_stages i SET position=(v.ordinality-1)::int,version=1,updated_by=$1,updated_at='2026-12-01T00:00:00Z',deleted_at=NULL
FROM unnest($3::text[]) WITH ORDINALITY AS v(id,ordinality)
WHERE i.user_id=$1 AND i.trip_id=$2::uuid AND i.id=v.id::uuid`, f.user, f.trip, f.ids)
	f.exec(t, "DELETE FROM travel_notifications WHERE trip_owner_id=$1 AND trip_id=$2::uuid", f.user, f.trip)
	if err := f.rdb.Del(f.ctx, fmt.Sprintf("chatnet:rate:feed:travel-stage-write:%d:%d", time.Now().Unix()/60, f.user)).Err(); err != nil {
		t.Fatal(err)
	}
}
func (f *stageOrderFixture) countNotices(t testing.TB, want int) {
	t.Helper()
	var count, distinct int
	if err := f.db.QueryRow(f.ctx, "SELECT count(*),count(DISTINCT stage_day) FROM travel_notifications WHERE trip_owner_id=$1 AND trip_id=$2::uuid AND user_id=$3 AND actor_id=$1 AND kind='travel_stage_changed'", f.user, f.trip, f.member).Scan(&count, &distinct); err != nil || count != want || distinct != want {
		t.Fatalf("notices=%d days=%d want=%d err=%v", count, distinct, want, err)
	}
}

func TestTravelStageOrderVolumeAtomicIntegration(t *testing.T) {
	f := newStageOrderFixture(t, 200, 4)
	f.addMember(t)
	items := f.items(true)
	var conflict struct {
		Latest *travelStage `json:"latest"`
	}
	items[100].Version = 2
	items[150].ID = uuid.NewString()
	w := f.order(items)
	if w.Code != 409 || json.Unmarshal(w.Body.Bytes(), &conflict) != nil || conflict.Latest == nil || conflict.Latest.ID != f.ids[100] || conflict.Latest.Version != 1 || conflict.Latest.Note != "note 100" {
		t.Fatalf("first stale conflict: %d %s", w.Code, w.Body.String())
	}
	f.check(t, false)
	f.countNotices(t, 0)
	items = f.items(true)
	items[100].ID = uuid.NewString()
	items[150].Version = 2
	w = f.order(items)
	conflict.Latest = nil
	if w.Code != 409 || json.Unmarshal(w.Body.Bytes(), &conflict) != nil || conflict.Latest != nil {
		t.Fatalf("first missing conflict %d %s", w.Code, w.Body.String())
	}
	f.check(t, false)
	f.countNotices(t, 0)
	f.exec(t, "UPDATE travel_trip_stages SET deleted_at=NOW() WHERE user_id=$1 AND trip_id=$2::uuid AND id=$3::uuid", f.user, f.trip, f.ids[99])
	w = f.order(f.items(true))
	conflict.Latest = nil
	if w.Code != 409 || json.Unmarshal(w.Body.Bytes(), &conflict) != nil || conflict.Latest == nil || !conflict.Latest.Deleted || conflict.Latest.ID != f.ids[99] || conflict.Latest.Note != "" {
		t.Fatalf("deleted conflict %d", w.Code)
	}
	f.exec(t, "UPDATE travel_trip_stages SET deleted_at=NULL WHERE user_id=$1 AND trip_id=$2::uuid AND id=$3::uuid", f.user, f.trip, f.ids[99])
	f.check(t, false)
	f.countNotices(t, 0)
	if w = f.order(f.items(false)); w.Code != 204 {
		t.Fatalf("no-op %d", w.Code)
	}
	f.check(t, false)
	f.countNotices(t, 0)
	f.trace.queries.Store(0)
	if w = f.order(f.items(true)); w.Code != 204 {
		t.Fatalf("reorder %d %s", w.Code, w.Body.String())
	}
	if q := f.trace.queries.Load(); q > 12 {
		t.Fatalf("large reorder used %d SQL executions, want at most 12", q)
	}
	f.check(t, true)
	f.countNotices(t, 4)
}

// A failure while inserting notices, or at commit after all stage and notice
// writes, must not expose a partially saved itinerary or a false invalidation.
func TestTravelStageOrderNoticeFailureIntegration(t *testing.T) {
	f := newStageOrderFixture(t, 6, 3)
	f.addMember(t)
	ctx, cancel := context.WithTimeout(f.ctx, 30*time.Second)
	defer cancel()
	var dbName, schema string
	if err := f.db.QueryRow(ctx, "SELECT current_database(), current_schema()").Scan(&dbName, &schema); err != nil || (!strings.HasPrefix(dbName, "test_") && dbName != "chatnet_it") || schema != "public" {
		t.Fatal("notice failure injection requires public disposable test database")
	}
	type subscriber struct {
		channel string
		events  <-chan *redis.Message
	}
	var subscribers []subscriber
	for _, id := range []int64{f.user, f.member} {
		channel := authx.UserChannel(id)
		sub := f.rdb.Subscribe(ctx, channel)
		defer sub.Close()
		if _, err := sub.Receive(ctx); err != nil {
			t.Fatal(err)
		}
		subscribers = append(subscribers, subscriber{channel, sub.Channel()})
	}
	// Both publisher calls complete before the handler returns. A marker on
	// the same Redis channel bounds observation without a speculative sleep.
	checkEvents := func(t *testing.T, owner, member []string) {
		t.Helper()
		for i, sub := range subscribers {
			marker := "stage-fixture-marker-" + uuid.NewString()
			if n, err := f.rdb.Publish(ctx, sub.channel, marker).Result(); err != nil || n < 1 {
				t.Fatal("cannot observe fixture channel", err)
			}
			var got []string
			for {
				select {
				case msg, ok := <-sub.events:
					if !ok {
						t.Fatal("fixture channel closed")
					}
					if msg.Payload == marker {
						want := owner
						if i == 1 {
							want = member
						}
						if !slices.Equal(got, want) {
							t.Fatalf("actor %d events %v want %v", i, got, want)
						}
						goto nextSubscriber
					}
					var event struct {
						Type        string
						TravelScope string
					}
					if err := json.Unmarshal([]byte(msg.Payload), &event); err != nil {
						t.Fatal("invalid fixture event", err)
					}
					if event.Type == "travel.updated" && event.TravelScope != travelScopeResources {
						t.Fatal("wrong travel scope")
					}
					got = append(got, event.Type)
				case <-ctx.Done():
					t.Fatal("fixture event marker timeout")
				}
			}
		nextSubscriber:
		}
	}
	for _, deferred := range []bool{false, true} {
		t.Run(fmt.Sprintf("deferred=%v", deferred), func(t *testing.T) {
			ident := pgx.Identifier{"stage_notice_fault_" + strings.ReplaceAll(uuid.NewString(), "-", "")}.Sanitize()
			f.exec(t, "CREATE FUNCTION "+ident+"() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture notice fault'; END $$")
			t.Cleanup(func() {
				if _, err := f.db.Exec(context.Background(), "DROP FUNCTION "+ident+"()"); err != nil {
					t.Error(err)
				}
			})
			when := fmt.Sprintf(" FOR EACH ROW WHEN (NEW.trip_id = '%s'::uuid AND NEW.stage_day = '2026-12-02'::date) EXECUTE FUNCTION %s()", f.trip, ident)
			trigger := "CREATE TRIGGER " + ident + " BEFORE INSERT ON travel_notifications" + when
			if deferred {
				trigger = "CREATE CONSTRAINT TRIGGER " + ident + " AFTER INSERT ON travel_notifications DEFERRABLE INITIALLY DEFERRED" + when
			}
			f.exec(t, trigger)
			t.Cleanup(func() {
				if _, err := f.db.Exec(context.Background(), "DROP TRIGGER "+ident+" ON travel_notifications"); err != nil {
					t.Error(err)
				}
			})
			if w := f.order(f.items(true)); w.Code != 503 {
				t.Fatalf("fault should fail with 503: %d", w.Code)
			}
			f.check(t, false)
			f.countNotices(t, 0)
			checkEvents(t, nil, nil)
		})
	}
	// Both scoped faults are gone. The exact original versions remain usable.
	if w := f.order(f.items(true)); w.Code != 204 {
		t.Fatalf("retry failed: %d", w.Code)
	}
	f.check(t, true)
	f.countNotices(t, 3)
	checkEvents(t, []string{"travel.updated"}, []string{"travel.updated", "feed.notification.updated"})
	if w := f.order(f.items(true)); w.Code != 409 {
		t.Fatalf("stale retry status %d", w.Code)
	}
	f.check(t, true)
	f.countNotices(t, 3)
	checkEvents(t, nil, nil)
}

func TestTravelStageOrderVolumeMixedConcurrentIntegration(t *testing.T) {
	f := newStageOrderFixture(t, 200, 4)
	f.addMember(t)
	items := f.items(true)
	// Only two of the four days contain changed positions.
	for i := range items {
		if i%2 == 1 {
			items[i].Position = i
		}
	}
	start := make(chan struct{})
	results := make(chan int, 2)
	for range 2 {
		go func() {
			<-start
			results <- f.order(items).Code
		}()
	}
	close(start)
	a, b := <-results, <-results
	if !((a == 204 && b == 409) || (a == 409 && b == 204)) {
		t.Fatalf("same version concurrent reorder returned %d, %d", a, b)
	}
	f.checkModel(t, func(i int) bool { return i%2 == 0 })
	f.countNotices(t, 2)
}

func TestTravelStageOrderVolumeConflictVisibilityIntegration(t *testing.T) {
	f := newStageOrderFixture(t, 2, 1)
	f.addMember(t)
	f.exec(t, "UPDATE travel_trip_members SET can_edit_stages=true WHERE user_id=$1 AND trip_id=$2::uuid AND member_id=$3", f.user, f.trip, f.member)
	var post int64
	if err := f.db.QueryRow(f.ctx, "INSERT INTO posts(user_id,content,visibility) VALUES($1,'private fixture','private') RETURNING id", f.user).Scan(&post); err != nil {
		t.Fatal(err)
	}
	f.exec(t, "UPDATE travel_trip_stages SET post_id=$4 WHERE user_id=$1 AND trip_id=$2::uuid AND id=$3::uuid", f.user, f.trip, f.ids[1], post)
	var ownerName, memberName string
	if err := f.db.QueryRow(f.ctx, "SELECT (SELECT username FROM users WHERE id=$1),(SELECT username FROM users WHERE id=$2)", f.user, f.member).Scan(&ownerName, &memberName); err != nil {
		t.Fatal(err)
	}
	memberToken, err := authx.Sign("travel-import-volume", f.member, memberName, memberName)
	if err != nil {
		t.Fatal(err)
	}
	s := &server{db: f.db, redis: f.rdb}
	mux := http.NewServeMux()
	mux.HandleFunc("PUT /api/feed/travel/shared/{username}/{id}/stages/order", s.reorderTravelStages)
	handler := authx.Middleware("travel-import-volume", mux)
	items := f.items(true)
	items[1].Version = 2
	raw, _ := json.Marshal(map[string]any{"items": items})
	memberOrder := func() *httptest.ResponseRecorder {
		r := httptest.NewRequest("PUT", "/api/feed/travel/shared/"+ownerName+"/"+f.trip+"/stages/order", strings.NewReader(string(raw)))
		r.Header.Set("Authorization", "Bearer "+memberToken)
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, r)
		return w
	}
	var conflict struct {
		Latest *travelStage `json:"latest"`
	}
	w := memberOrder()
	if w.Code != 409 || json.Unmarshal(w.Body.Bytes(), &conflict) != nil || conflict.Latest == nil || conflict.Latest.ID != f.ids[1] || conflict.Latest.PostID != nil {
		t.Fatalf("private post conflict leaked or wrong status: %d", w.Code)
	}
	w = f.order(items)
	conflict.Latest = nil
	if w.Code != 409 || json.Unmarshal(w.Body.Bytes(), &conflict) != nil || conflict.Latest == nil || conflict.Latest.PostID == nil || *conflict.Latest.PostID != post {
		t.Fatalf("owner conflict lost allowed reference: %d", w.Code)
	}
	f.exec(t, "UPDATE travel_trip_members SET can_edit_stages=false WHERE user_id=$1 AND trip_id=$2::uuid AND member_id=$3", f.user, f.trip, f.member)
	if w = memberOrder(); w.Code != 403 {
		t.Fatalf("revoked editor status %d", w.Code)
	}
	f.check(t, false)
	f.countNotices(t, 0)
}

func BenchmarkTravelStageOrderVolume(b *testing.B) {
	for _, tc := range []struct {
		n, days int
		change  bool
	}{{1, 1, true}, {50, 1, true}, {200, 1, true}, {200, 4, true}, {200, 4, false}} {
		b.Run(fmt.Sprintf("n%d_days%d_change%t", tc.n, tc.days, tc.change), func(b *testing.B) {
			f := newStageOrderFixture(b, tc.n, tc.days)
			items := f.items(tc.change)
			lat := make([]int64, b.N)
			var queries int64
			b.ReportAllocs()
			b.ResetTimer()
			for i := range lat {
				b.StopTimer()
				f.reset(b)
				f.trace.queries.Store(0)
				b.StartTimer()
				start := time.Now()
				w := f.order(items)
				lat[i] = time.Since(start).Nanoseconds()
				b.StopTimer()
				queries += f.trace.queries.Load()
				if w.Code != 204 {
					b.Fatalf("order status %d", w.Code)
				}
				f.check(b, tc.change)
				b.StartTimer()
			}
			b.StopTimer()
			sort.Slice(lat, func(i, j int) bool { return lat[i] < lat[j] })
			b.ReportMetric(float64(queries)/float64(b.N), "sql/op")
			b.ReportMetric(float64(lat[(len(lat)*95+99)/100-1]), "p95-ns")
		})
	}
}
