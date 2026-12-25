package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
)

type activityListFixture struct {
	handler               http.Handler
	path, token, outsider string
	ids                   []int64
	events                []groupActivityEvent
	blocked               map[int]bool
	voters                int
}

func activityListSetup(tb testing.TB, db *pgxpool.Pool, n, voters, unrelated int) activityListFixture {
	tb.Helper()
	ctx := context.Background()
	prefix := fmt.Sprintf("activityfixture_%d", time.Now().UnixNano())
	exec := func(q string, args ...any) {
		tb.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			tb.Fatal(e)
		}
	}
	rows, e := db.Query(ctx, `INSERT INTO users(email,username,password_hash,display_name)
 SELECT $1||i||'@example.invalid',$1||i,'!',$1||i FROM generate_series(0,$2) i ORDER BY i RETURNING id`, prefix, voters)
	if e != nil {
		tb.Fatal(e)
	}
	var users []int64
	for rows.Next() {
		var id int64
		if e = rows.Scan(&id); e != nil {
			rows.Close()
			tb.Fatal(e)
		}
		users = append(users, id)
	}
	rows.Close()
	if e = rows.Err(); e != nil || len(users) != voters+1 {
		tb.Fatalf("users: %d %v", len(users), e)
	}
	tb.Cleanup(func() {
		_, e := db.Exec(ctx, "DELETE FROM users WHERE id=ANY($1::bigint[])", users)
		if e != nil {
			tb.Error(e)
		}
	})
	var room, other int64
	if e = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','activity benchmark',$1) RETURNING id", users[0]).Scan(&room); e != nil {
		tb.Fatal(e)
	}
	if e = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','unrelated benchmark',$1) RETURNING id", users[0]).Scan(&other); e != nil {
		tb.Fatal(e)
	}
	tb.Cleanup(func() {
		_, e := db.Exec(ctx, "DELETE FROM conversations WHERE id=ANY($1::bigint[])", []int64{room, other})
		if e != nil {
			tb.Error(e)
		}
	})
	exec(`INSERT INTO conversation_members(conversation_id,user_id,role) SELECT $1,u,CASE WHEN u=$2 THEN 'owner' ELSE 'member' END FROM unnest($3::bigint[]) u`, room, users[0], users[:voters])
	blocked := map[int]bool{}
	for i := 1; i < voters; i++ {
		if i == 1 || i == 2 || i%7 == 0 {
			blocked[i] = true
			if i%2 == 0 {
				exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", users[i], users[0])
			} else {
				exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", users[0], users[i])
			}
		}
	}
	// Unrelated activities and votes cannot contaminate the selected group.
	if unrelated > 0 {
		exec(`INSERT INTO group_activities(conversation_id,creator_id,kind,title,options) SELECT $1,$2,'poll','other '||i,'["A","B","C"]' FROM generate_series(1,$3) i`, other, users[0], unrelated)
		exec(`INSERT INTO group_activity_votes(activity_id,user_id,option_index) SELECT a.id,u,0 FROM group_activities a CROSS JOIN unnest($2::bigint[]) u WHERE a.conversation_id=$1`, other, users[:min(voters, 8)])
	}
	rows, e = db.Query(ctx, `INSERT INTO group_activities(conversation_id,creator_id,kind,title,options,poll_multiple_choice,poll_anonymous,pinned_at,reminder_cancelled_at)
 SELECT $1,CASE WHEN i%47=0 THEN $3::bigint WHEN i%49=0 THEN $4::bigint ELSE $2::bigint END,
 CASE WHEN i%53=0 THEN 'reminder' ELSE 'poll' END,'fixture-'||i,
 CASE WHEN i%53=0 THEN '[]'::jsonb ELSE '["A","B","C"]'::jsonb END, i%53<>0, i%3=0 AND i%53<>0,
 CASE WHEN i<=100 THEN TIMESTAMPTZ '2026-01-01 00:00:00+00' END,
 CASE WHEN i%53=0 THEN NOW() END
 FROM generate_series(1,$5) i ORDER BY i RETURNING id`, room, users[0], users[1], users[2], n)
	if e != nil {
		tb.Fatal(e)
	}
	var ids []int64
	for rows.Next() {
		var id int64
		if e = rows.Scan(&id); e != nil {
			rows.Close()
			tb.Fatal(e)
		}
		ids = append(ids, id)
	}
	rows.Close()
	if e = rows.Err(); e != nil || len(ids) != n {
		tb.Fatalf("activities: %d %v", len(ids), e)
	}
	exec(`INSERT INTO group_activity_votes(activity_id,user_id,option_index,option_indices)
 SELECT a,u,CASE WHEN ord%5=0 THEN 2 ELSE 1 END,
 CASE ord%5 WHEN 2 THEN ARRAY[2,0] WHEN 3 THEN ARRAY[]::integer[] WHEN 4 THEN ARRAY[7,-1,0] ELSE NULL END
 FROM unnest($1::bigint[]) a CROSS JOIN unnest($2::bigint[]) WITH ORDINALITY v(u,ord)`, ids, users[:voters])
	// The latest 200 event references differ from the latest 200 activity IDs.
	eventIDs := ids
	if n >= 550 {
		eventIDs = append(slices.Clone(ids[:50]), ids[100:300]...)
	}
	rows, e = db.Query(ctx, `INSERT INTO group_activity_events(conversation_id,activity_id,actor_id,kind)
 SELECT $1,a,CASE WHEN ord%7=0 THEN $3::bigint ELSE $2::bigint END,CASE WHEN ord%3=0 THEN 'voted' ELSE 'created' END
 FROM unnest($4::bigint[]) WITH ORDINALITY i(a,ord) ORDER BY ord
 RETURNING id,activity_id,kind,actor_id,created_at`, room, users[0], users[1], eventIDs)
	if e != nil {
		tb.Fatal(e)
	}
	var events []groupActivityEvent
	for rows.Next() {
		var ev groupActivityEvent
		var actor int64
		if e = rows.Scan(&ev.ID, &ev.ActivityID, &ev.Kind, &actor, &ev.CreatedAt); e != nil {
			rows.Close()
			tb.Fatal(e)
		}
		if actor == users[0] {
			ev.ActorName = prefix + "0"
		} else {
			ev.ActorName = prefix + "1"
		}
		events = append(events, ev)
	}
	rows.Close()
	if e = rows.Err(); e != nil {
		tb.Fatal(e)
	}
	exec("ANALYZE group_activities, group_activity_votes, group_activity_events, user_blocks")
	token, e := authx.Sign("activity-fixture", users[0], prefix+"0", prefix+"0")
	if e != nil {
		tb.Fatal(e)
	}
	outsider, e := authx.Sign("activity-fixture", users[voters], prefix+fmt.Sprint(voters), prefix+fmt.Sprint(voters))
	if e != nil {
		tb.Fatal(e)
	}
	s := &server{db: db}
	mux := http.NewServeMux()
	mux.Handle("GET /api/conversations/{id}/activities", authx.Middleware("activity-fixture", http.HandlerFunc(s.listGroupActivities)))
	return activityListFixture{mux, fmt.Sprintf("/api/conversations/%d/activities", room), token, outsider, ids, events, blocked, voters}
}

func (f activityListFixture) request(token string) *httptest.ResponseRecorder {
	r := httptest.NewRequest("GET", f.path, nil)
	r.Header.Set("Authorization", "Bearer "+token)
	w := httptest.NewRecorder()
	f.handler.ServeHTTP(w, r)
	return w
}

func (f activityListFixture) verify(tb testing.TB, w *httptest.ResponseRecorder) {
	tb.Helper()
	var got struct {
		Activities []groupActivity
		Events     []groupActivityEvent
	}
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &got) != nil {
		tb.Fatalf("status %d body %.200s", w.Code, w.Body.String())
	}
	index := map[int64]int{}
	selected := map[int64]bool{}
	for i, id := range f.ids {
		index[id] = i + 1
		if i < 100 || i >= max(0, len(f.ids)-200) {
			selected[id] = true
		}
	}
	for _, ev := range f.events[max(0, len(f.events)-200):] {
		selected[ev.ActivityID] = true
	}
	visible := func(i int) bool { return i%47 != 0 && i%49 != 0 && i%53 != 0 }
	var want []int64
	for i := min(100, len(f.ids)) - 1; i >= 0; i-- {
		if selected[f.ids[i]] && visible(i+1) {
			want = append(want, f.ids[i])
		}
	}
	for i := len(f.ids) - 1; i >= 100; i-- {
		if selected[f.ids[i]] && visible(i+1) {
			want = append(want, f.ids[i])
		}
	}
	want = want[:min(400, len(want))]
	if len(got.Activities) != len(want) {
		tb.Fatalf("activities %d want %d", len(got.Activities), len(want))
	}
	counts := []int{0, 0, 0}
	for i := 0; i < f.voters; i++ {
		if f.blocked[i] {
			continue
		}
		switch (i + 1) % 5 {
		case 0:
			counts[2]++
		case 1:
			counts[1]++
		case 2:
			counts[0]++
			counts[2]++
		case 4:
			counts[0]++
		}
	}
	for i, a := range got.Activities {
		if a.ID != want[i] || a.MyVote == nil || *a.MyVote != 1 || !slices.Equal(a.MyVotes, []int{1}) || !slices.Equal(a.Counts, counts) || a.Anonymous != (index[a.ID]%3 == 0) {
			tb.Fatalf("activity %d invalid: id=%d want=%d counts=%v want=%v", i, a.ID, want[i], a.Counts, counts)
		}
	}
	var events []groupActivityEvent
	for i := len(f.events) - 1; i >= 0 && len(events) < 200; i-- {
		e := f.events[i]
		if !visible(index[e.ActivityID]) || (i+1)%7 == 0 || index[e.ActivityID]%3 == 0 && e.Kind == "voted" {
			continue
		}
		events = append(events, e)
	}
	if len(got.Events) != len(events) {
		tb.Fatalf("events %d want %d", len(got.Events), len(events))
	}
	for i, e := range got.Events {
		want := events[i]
		if e.ID != want.ID || e.ActivityID != want.ActivityID || e.Kind != want.Kind || e.ActorName != want.ActorName || !e.CreatedAt.Equal(want.CreatedAt) {
			tb.Fatalf("event %d differs: %+v vs %+v", i, e, want)
		}
	}
}

func TestGroupActivityListWindowIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
	}
	ctx := context.Background()
	db, e := pgxpool.New(ctx, dsn)
	if e != nil {
		t.Fatal(e)
	}
	t.Cleanup(db.Close)
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	f := activityListSetup(t, db, 550, 20, 200)
	f.verify(t, f.request(f.token))
	if w := f.request(f.outsider); w.Code != 403 {
		t.Fatalf("outsider status %d", w.Code)
	}
	// Legacy records can contain repeated or empty arrays. Count each stored
	// occurrence, but return the viewer's selected indexes only once in order.
	var owner int64
	if e = db.QueryRow(ctx, "SELECT creator_id FROM group_activities WHERE id=$1", f.ids[0]).Scan(&owner); e != nil {
		t.Fatal(e)
	}
	find := func() groupActivity {
		t.Helper()
		w := f.request(f.token)
		var result struct{ Activities []groupActivity }
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &result) != nil {
			t.Fatalf("status %d", w.Code)
		}
		for _, a := range result.Activities {
			if a.ID == f.ids[0] {
				return a
			}
		}
		t.Fatal("missing pinned fixture")
		return groupActivity{}
	}
	old := find()
	if _, e = db.Exec(ctx, "UPDATE group_activity_votes SET option_indices=ARRAY[0,0,2] WHERE activity_id=$1 AND user_id=$2", f.ids[0], owner); e != nil {
		t.Fatal(e)
	}
	a := find()
	want := []int{old.Counts[0] + 2, old.Counts[1] - 1, old.Counts[2] + 1}
	if !slices.Equal(a.Counts, want) || !slices.Equal(a.MyVotes, []int{0, 2}) || a.MyVote == nil || *a.MyVote != 0 {
		t.Fatalf("duplicate stored choice not preserved: %+v", a)
	}
	if _, e = db.Exec(ctx, "UPDATE group_activity_votes SET option_indices=NULL WHERE activity_id=$1 AND user_id=$2", f.ids[0], owner); e != nil {
		t.Fatal(e)
	}
	// A deleted creator is still visible; SQL NULL is not a blocked user.
	if _, e = db.Exec(ctx, "UPDATE group_activities SET creator_id=NULL WHERE id=$1", f.ids[0]); e != nil {
		t.Fatal(e)
	}
	a = find()
	if a.CreatorName != "Thành viên đã rời" || !slices.Equal(a.Counts, old.Counts) || !slices.Equal(a.MyVotes, old.MyVotes) {
		t.Fatalf("deleted creator changed votes: %+v", a)
	}
	f.verify(t, f.request(f.token))
	empty := activityListSetup(t, db, 0, 3, 0)
	empty.verify(t, empty.request(empty.token))

}

func BenchmarkGroupActivityList(b *testing.B) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		b.Skip("isolated PostgreSQL required")
	}
	ctx := context.Background()
	cfg, e := pgxpool.ParseConfig(dsn)
	if e != nil {
		b.Fatal(e)
	}
	qt := &conversationQueryTrace{}
	cfg.ConnConfig.Tracer = qt
	db, e := pgxpool.NewWithConfig(ctx, cfg)
	if e != nil {
		b.Fatal(e)
	}
	b.Cleanup(db.Close)
	if e = database.Migrate(ctx, db); e != nil {
		b.Fatal(e)
	}
	for _, tc := range []struct{ n, voters, unrelated int }{{1, 3, 0}, {20, 8, 0}, {550, 128, 2500}} {
		b.Run(fmt.Sprintf("%d/%d", tc.n, tc.voters), func(b *testing.B) {
			f := activityListSetup(b, db, tc.n, tc.voters, tc.unrelated)
			f.verify(b, f.request(f.token))
			lat := make([]int64, b.N)
			var queries int64
			b.ReportAllocs()
			b.ResetTimer()
			for i := range lat {
				qt.queries.Store(0)
				start := time.Now()
				w := f.request(f.token)
				lat[i] = time.Since(start).Nanoseconds()
				b.StopTimer()
				queries += qt.queries.Load()
				f.verify(b, w)
				b.StartTimer()
			}
			b.StopTimer()
			slices.Sort(lat)
			b.ReportMetric(float64(queries)/float64(b.N), "sql-queries/op")
			for _, q := range []int{50, 95, 99} {
				b.ReportMetric(float64(lat[(q*b.N+99)/100-1]), fmt.Sprintf("p%d-ns", q))
			}
		})
	}
}
