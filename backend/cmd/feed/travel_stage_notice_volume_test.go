package main

import (
	"fmt"
	"sort"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

type stageNoticeFixture struct {
	*importVolumeFixture
	trip, otherTrip string
	members         []int64
}

func newStageNoticeFixture(t testing.TB, n int) *stageNoticeFixture {
	t.Helper()
	f := &stageNoticeFixture{importVolumeFixture: newImportVolumeFixture(t), trip: uuid.NewString(), otherTrip: uuid.NewString()}
	f.exec(t, "INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2::uuid,'notice fixture','fixture','2026-01-01','2026-12-31'),($1,$3::uuid,'other fixture','fixture','2026-01-01','2026-12-31')", f.user, f.trip, f.otherTrip)
	t.Cleanup(func() {
		f.exec(t, "DELETE FROM travel_trips WHERE user_id=$1 AND id IN ($2::uuid,$3::uuid)", f.user, f.trip, f.otherTrip)
		if len(f.members) > 0 {
			f.exec(t, "DELETE FROM users WHERE id=ANY($1::bigint[])", f.members)
		}
	})
	for i := range n {
		var id int64
		name := fmt.Sprintf("notice_volume_%d_%d", time.Now().UnixNano(), i)
		if err := f.db.QueryRow(f.ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&id); err != nil {
			t.Fatal(err)
		}
		f.members = append(f.members, id)
	}
	if n > 0 {
		f.exec(t, "INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) SELECT $1,$2::uuid,member_id,true FROM unnest($3::bigint[]) AS v(member_id)", f.user, f.trip, f.members)
	}
	return f
}
func (f *stageNoticeFixture) exec(t testing.TB, q string, args ...any) {
	t.Helper()
	if _, err := f.db.Exec(f.ctx, q, args...); err != nil {
		t.Fatal(err)
	}
}
func noticeDays(n int) map[string]bool {
	out := map[string]bool{}
	for i := range n {
		out[time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC).AddDate(0, 0, i).Format("2006-01-02")] = true
	}
	return out
}

type stageNoticePair struct {
	user int64
	day  string
}

func (f *stageNoticeFixture) checkNew(t testing.TB, tx pgx.Tx, ids []int64, actor int64, want map[stageNoticePair]bool) {
	t.Helper()
	if len(ids) != len(want) {
		t.Fatalf("new notices=%d want=%d", len(ids), len(want))
	}
	rows, err := tx.Query(f.ctx, `SELECT id,trip_owner_id,trip_id::text,user_id,actor_id,kind,stage_day::text,read_at IS NULL,dismissed_at IS NULL
FROM travel_notifications WHERE id=ANY($1::bigint[])`, ids)
	if err != nil {
		t.Fatal(err)
	}
	defer rows.Close()
	seen := map[stageNoticePair]bool{}
	count := 0
	for rows.Next() {
		var id, owner, user, gotActor int64
		var trip, kind, day string
		var unread, visible bool
		if err = rows.Scan(&id, &owner, &trip, &user, &gotActor, &kind, &day, &unread, &visible); err != nil {
			t.Fatal(err)
		}
		pair := stageNoticePair{user, day}
		if owner != f.user || trip != f.trip || gotActor != actor || kind != "travel_stage_changed" || !unread || !visible || !want[pair] || seen[pair] {
			t.Fatalf("unexpected new notice recipient/day %v", pair)
		}
		seen[pair] = true
		count++
	}
	if err = rows.Err(); err != nil || count != len(want) {
		t.Fatalf("notice result count %d err=%v", count, err)
	}
}
func (f *stageNoticeFixture) begin(t testing.TB) pgx.Tx {
	t.Helper()
	tx, err := f.db.Begin(f.ctx)
	if err != nil {
		t.Fatal(err)
	}
	if err = lockTravelStages(f.ctx, tx, f.user, f.trip); err != nil {
		tx.Rollback(f.ctx)
		t.Fatal(err)
	}
	return tx
}

func TestTravelStageNoticeVolumeModelIntegration(t *testing.T) {
	f := newStageNoticeFixture(t, 8)
	actor := f.members[0]
	f.exec(t, "UPDATE travel_trip_members SET accepted=false WHERE user_id=$1 AND trip_id=$2::uuid AND member_id=$3", f.user, f.trip, f.members[7])
	// Model excludes both directions of owner and editor blocks, plus pending invitees.
	f.exec(t, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2),($3,$1),($4,$5),($6,$4)", actor, f.members[2], f.members[3], f.user, f.members[4], f.members[5])
	tx := f.begin(t)
	defer tx.Rollback(f.ctx)
	seed := func(trip string, user, by int64, kind string, day any, age string) int64 {
		t.Helper()
		var id int64
		if err := tx.QueryRow(f.ctx, `INSERT INTO travel_notifications(trip_owner_id,trip_id,user_id,actor_id,kind,stage_day,created_at,read_at,dismissed_at)
VALUES($1,$2::uuid,$3,$4,$5,$6::date,NOW()-$7::interval,NOW(),NOW()) RETURNING id`, f.user, trip, user, by, kind, day, age).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	recent := seed(f.trip, f.user, actor, "travel_stage_changed", "2026-01-01", "9 minutes")
	seed(f.trip, f.user, actor, "travel_stage_changed", "2026-01-02", "10 minutes") // strict boundary: new permitted
	seed(f.trip, f.members[1], actor, "travel_stage_changed", "2026-01-03", "11 minutes")
	seed(f.trip, f.members[6], actor, "travel_stage_changed", "2026-01-04", "1 minute")
	seed(f.trip, f.user, f.members[1], "travel_stage_changed", "2026-01-05", "1 minute")
	seed(f.otherTrip, f.user, actor, "travel_stage_changed", "2026-01-05", "1 minute")
	seed(f.trip, f.user, actor, "travel_accepted", nil, "1 minute")
	days := noticeDays(200)
	want := map[stageNoticePair]bool{}
	for _, u := range []int64{f.user, f.members[1], f.members[6]} {
		for day := range days {
			want[stageNoticePair{u, day}] = true
		}
	}
	delete(want, stageNoticePair{f.user, "2026-01-01"})
	delete(want, stageNoticePair{f.members[6], "2026-01-04"})
	f.trace.queries.Store(0)
	ids, err := insertTravelStageNotices(f.ctx, tx, f.user, f.trip, actor, days)
	if err != nil {
		t.Fatal(err)
	}
	if q := f.trace.queries.Load(); q != 1 {
		t.Fatalf("200 day notice set used %d SQL executions, want 1", q)
	}
	f.checkNew(t, tx, ids, actor, want)
	var unchanged bool
	if err = tx.QueryRow(f.ctx, "SELECT created_at=NOW()-INTERVAL '9 minutes' AND read_at=NOW() AND dismissed_at=NOW() FROM travel_notifications WHERE id=$1", recent).Scan(&unchanged); err != nil || !unchanged {
		t.Fatal("coalesced row mutated", err)
	}
	ids, err = insertTravelStageNotices(f.ctx, tx, f.user, f.trip, actor, days)
	if err != nil || len(ids) != 0 {
		t.Fatalf("repeat notice returned %d err=%v", len(ids), err)
	}
	f.trace.queries.Store(0)
	ids, err = insertTravelStageNotices(f.ctx, tx, f.user, f.trip, actor, nil)
	if err != nil || len(ids) != 0 {
		t.Fatalf("empty notice returned %d err=%v", len(ids), err)
	}
	if q := f.trace.queries.Load(); q != 0 {
		t.Fatalf("empty notice performed %d SQL executions", q)
	}
	if err = tx.Rollback(f.ctx); err != nil {
		t.Fatal(err)
	}
	var count int
	if err = f.db.QueryRow(f.ctx, "SELECT count(*) FROM travel_notifications WHERE trip_owner_id=$1 AND trip_id=$2::uuid", f.user, f.trip).Scan(&count); err != nil || count != 0 {
		t.Fatalf("rollback count=%d err=%v", count, err)
	}
}

func TestTravelStageNoticeVolumeConcurrentIntegration(t *testing.T) {
	f := newStageNoticeFixture(t, 3)
	days := noticeDays(30)
	start := make(chan struct{})
	type result struct {
		n   int
		err error
	}
	out := make(chan result, 2)
	for range 2 {
		go func() {
			<-start
			tx, err := f.db.Begin(f.ctx)
			if err != nil {
				out <- result{err: err}
				return
			}
			defer tx.Rollback(f.ctx)
			if err = lockTravelStages(f.ctx, tx, f.user, f.trip); err != nil {
				out <- result{err: err}
				return
			}
			ids, err := insertTravelStageNotices(f.ctx, tx, f.user, f.trip, f.user, days)
			if err == nil {
				err = tx.Commit(f.ctx)
			}
			out <- result{len(ids), err}
		}()
	}
	close(start)
	a, b := <-out, <-out
	if a.err != nil || b.err != nil || !((a.n == 90 && b.n == 0) || (a.n == 0 && b.n == 90)) {
		t.Fatalf("concurrent notices %v %v", a, b)
	}
	var count, distinct int
	if err := f.db.QueryRow(f.ctx, "SELECT count(*),count(DISTINCT (user_id,stage_day)) FROM travel_notifications WHERE trip_owner_id=$1 AND trip_id=$2::uuid", f.user, f.trip).Scan(&count, &distinct); err != nil || count != 90 || distinct != 90 {
		t.Fatalf("persisted count=%d unique=%d err=%v", count, distinct, err)
	}
}

func TestTravelStageNoticeVolumeHandlerIntegration(t *testing.T) {
	f := newStageOrderFixture(t, 200, 200)
	f.addMember(t)
	f.exec(t, "UPDATE travel_trips SET end_date='2026-12-01'::date+199 WHERE user_id=$1 AND id=$2::uuid", f.user, f.trip)
	f.trace.queries.Store(0)
	if w := f.order(f.items(true)); w.Code != 204 {
		t.Fatalf("200 day reorder status %d", w.Code)
	}
	if q := f.trace.queries.Load(); q > 10 {
		t.Fatalf("200 day reorder SQL executions=%d want at most 10", q)
	}
	f.countNotices(t, 200)
	var matched int
	if err := f.db.QueryRow(f.ctx, `SELECT count(*) FROM travel_notifications n JOIN travel_trip_stages i ON i.user_id=n.trip_owner_id AND i.trip_id=n.trip_id AND i.day=n.stage_day
WHERE n.trip_owner_id=$1 AND n.trip_id=$2::uuid AND n.user_id=$3 AND n.actor_id=$1 AND i.version=2 AND i.position>=1000`, f.user, f.trip, f.member).Scan(&matched); err != nil || matched != 200 {
		t.Fatalf("notice/stage parity %d err=%v", matched, err)
	}
	if w := f.order(f.items(true)); w.Code != 409 {
		t.Fatalf("stale reorder status %d", w.Code)
	}
	f.countNotices(t, 200)
}

func BenchmarkTravelStageNoticeVolume(b *testing.B) {
	for _, tc := range []struct{ days, members int }{{1, 0}, {1, 1}, {1, 50}, {30, 10}, {200, 0}, {200, 10}, {200, 50}} {
		b.Run(fmt.Sprintf("days%d_members%d", tc.days, tc.members), func(b *testing.B) {
			f := newStageNoticeFixture(b, tc.members)
			days := noticeDays(tc.days)
			want := map[stageNoticePair]bool{}
			for _, u := range f.members {
				for day := range days {
					want[stageNoticePair{u, day}] = true
				}
			}
			lat := make([]int64, b.N)
			var queries int64
			b.ReportAllocs()
			b.ResetTimer()
			for i := range lat {
				b.StopTimer()
				tx := f.begin(b)
				f.trace.queries.Store(0)
				b.StartTimer()
				start := time.Now()
				ids, err := insertTravelStageNotices(f.ctx, tx, f.user, f.trip, f.user, days)
				lat[i] = time.Since(start).Nanoseconds()
				b.StopTimer()
				queries += f.trace.queries.Load()
				if err != nil {
					tx.Rollback(f.ctx)
					b.Fatal(err)
				}
				f.checkNew(b, tx, ids, f.user, want)
				if err = tx.Rollback(f.ctx); err != nil {
					b.Fatal(err)
				}
				b.StartTimer()
			}
			b.StopTimer()
			sort.Slice(lat, func(i, j int) bool { return lat[i] < lat[j] })
			b.ReportMetric(float64(queries)/float64(b.N), "sql/op")
			b.ReportMetric(float64(lat[(len(lat)*95+99)/100-1]), "p95-ns")
		})
	}
}

func BenchmarkTravelStageNoticeCoalesced(b *testing.B) {
	for _, tc := range []struct{ days, members int }{{1, 1}, {30, 10}, {200, 10}, {200, 50}} {
		b.Run(fmt.Sprintf("days%d_members%d", tc.days, tc.members), func(b *testing.B) {
			f := newStageNoticeFixture(b, tc.members)
			days := noticeDays(tc.days)
			tx := f.begin(b)
			ids, err := insertTravelStageNotices(f.ctx, tx, f.user, f.trip, f.user, days)
			if err != nil || len(ids) != tc.days*tc.members {
				tx.Rollback(f.ctx)
				b.Fatalf("seed count=%d err=%v", len(ids), err)
			}
			if err = tx.Commit(f.ctx); err != nil {
				b.Fatal(err)
			}
			lat := make([]int64, b.N)
			var queries int64
			b.ReportAllocs()
			b.ResetTimer()
			for i := range lat {
				b.StopTimer()
				tx = f.begin(b)
				f.trace.queries.Store(0)
				b.StartTimer()
				start := time.Now()
				ids, err = insertTravelStageNotices(f.ctx, tx, f.user, f.trip, f.user, days)
				lat[i] = time.Since(start).Nanoseconds()
				b.StopTimer()
				queries += f.trace.queries.Load()
				if err != nil || len(ids) != 0 {
					tx.Rollback(f.ctx)
					b.Fatalf("coalesced count=%d err=%v", len(ids), err)
				}
				if err = tx.Rollback(f.ctx); err != nil {
					b.Fatal(err)
				}
				b.StartTimer()
			}
			b.StopTimer()
			sort.Slice(lat, func(i, j int) bool { return lat[i] < lat[j] })
			b.ReportMetric(float64(queries)/float64(b.N), "sql/op")
			b.ReportMetric(float64(lat[(len(lat)*95+99)/100-1]), "p95-ns")
		})
	}
}
