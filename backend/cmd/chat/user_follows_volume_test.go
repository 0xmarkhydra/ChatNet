package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
)

type followVolumeFixture struct {
	db                    *pgxpool.Pool
	trace                 *conversationQueryTrace
	s                     *server
	viewer, owner         int64
	token, ownerToken     string
	actors                []followUser
	blocked               map[int64]bool
	followsIn, followsOut map[int64]bool
}
type followVolumePage struct {
	Items      []followUser `json:"items"`
	NextCursor int64        `json:"nextCursor"`
}

func newFollowVolumeFixture(t testing.TB, n, contacts int) *followVolumeFixture {
	t.Helper()
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("disposable PostgreSQL required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") && cfg.ConnConfig.Database != "chatnet_it" {
		t.Fatal("requires disposable test database")
	}
	trace := &conversationQueryTrace{}
	cfg.ConnConfig.Tracer = trace
	ctx := context.Background()
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	f := &followVolumeFixture{db: db, trace: trace, s: &server{db: db}, blocked: map[int64]bool{}, followsIn: map[int64]bool{}, followsOut: map[int64]bool{}}
	prefix := fmt.Sprintf("fv_%d_", time.Now().UnixNano())
	rows, err := db.Query(ctx, `INSERT INTO users(email,username,password_hash,display_name,avatar_ref)
 SELECT $1||i||'@example.invalid',$1||i,'!',$1||i,CASE WHEN i%5=0 THEN 'fixture/avatar' ELSE '' END
 FROM generate_series(1,$2::int)i RETURNING id,username,display_name,COALESCE(avatar_ref,'')<>''`, prefix, n+contacts*2+2)
	if err != nil {
		t.Fatal(err)
	}
	var all []followUser
	for rows.Next() {
		var u followUser
		if err = rows.Scan(&u.ID, &u.Username, &u.DisplayName, &u.AvatarSet); err != nil {
			rows.Close()
			t.Fatal(err)
		}
		all = append(all, u)
	}
	rows.Close()
	if err = rows.Err(); err != nil || len(all) != n+contacts*2+2 {
		t.Fatalf("seed %d %v", len(all), err)
	}
	slices.SortFunc(all, func(a, b followUser) int {
		if a.ID < b.ID {
			return -1
		}
		if a.ID > b.ID {
			return 1
		}
		return 0
	})
	ids := make([]int64, len(all))
	for i, u := range all {
		ids[i] = u.ID
	}
	t.Cleanup(func() {
		for part := range slices.Chunk(ids, 250) {
			if _, e := db.Exec(context.Background(), "DELETE FROM users WHERE id=ANY($1::bigint[])", part); e != nil {
				t.Error(e)
			}
		}
	})
	f.viewer, f.owner = all[0].ID, all[1].ID
	f.token, err = authx.Sign("follow-volume", f.viewer, all[0].Username, all[0].DisplayName)
	if err != nil {
		t.Fatal(err)
	}
	f.ownerToken, err = authx.Sign("follow-volume", f.owner, all[1].Username, all[1].DisplayName)
	if err != nil {
		t.Fatal(err)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	var in, out, blocks, mutual []int64
	for i, u := range all[2 : n+2] {
		zero := int64(0)
		u.MutualFriendsCount = &zero
		if i%3 != 0 {
			in = append(in, u.ID)
			f.followsIn[u.ID] = true
		}
		if i%5 != 0 {
			out = append(out, u.ID)
			f.followsOut[u.ID] = true
		}
		if i%11 == 0 {
			blocks = append(blocks, u.ID)
			f.blocked[u.ID] = true
		}
		if i%97 == 1 && !f.blocked[u.ID] {
			one := int64(1)
			u.MutualFriendsCount = &one
			mutual = append(mutual, u.ID)
		}
		f.actors = append(f.actors, u)
	}
	in = append(in, f.viewer)
	out = append(out, f.viewer)
	f.followsIn[f.viewer] = true
	f.followsOut[f.viewer] = true
	f.actors = append(f.actors, all[0])
	exec("INSERT INTO user_follows(follower_id,followed_id) SELECT id,$1 FROM unnest($2::bigint[]) AS u(id)", f.owner, in)
	exec("INSERT INTO user_follows(follower_id,followed_id) SELECT $1,id FROM unnest($2::bigint[]) AS u(id)", f.owner, out)
	exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')", f.viewer, f.owner)
	exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) SELECT LEAST($1::bigint,id),GREATEST($1::bigint,id),$1,'accepted' FROM unnest($2::bigint[]) AS u(id)", f.owner, mutual)
	if contacts > 0 {
		exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) SELECT LEAST($1::bigint,id),GREATEST($1::bigint,id),$1,'accepted' FROM unnest($2::bigint[]) AS u(id)", f.viewer, ids[n+2:n+2+contacts])
		blocks = append(blocks, ids[n+2+contacts:]...)
	}
	for part := range slices.Chunk(blocks, 100) {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) SELECT CASE WHEN id%2=0 THEN $1::bigint ELSE id END,CASE WHEN id%2=0 THEN id ELSE $1::bigint END FROM unnest($2::bigint[]) AS u(id)", f.viewer, part)
	}
	exec("ANALYZE users; ANALYZE user_follows; ANALYZE friend_connections; ANALYZE user_blocks")
	return f
}
func (f *followVolumeFixture) get(target int64, followers bool, query, token string) *httptest.ResponseRecorder {
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	req := httptest.NewRequest("GET", "/api/users/follows?"+query, nil).WithContext(ctx)
	req.SetPathValue("id", strconv.FormatInt(target, 10))
	req.Header.Set("Authorization", "Bearer "+token)
	w := httptest.NewRecorder()
	authx.Middleware("follow-volume", http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { f.s.listUserFollows(w, r, followers) })).ServeHTTP(w, req)
	return w
}
func (f *followVolumeFixture) expected(followers bool, before int64, limit int) followVolumePage {
	set := f.followsOut
	if followers {
		set = f.followsIn
	}
	items := []followUser{}
	for _, u := range f.actors {
		if set[u.ID] && !f.blocked[u.ID] && (before == 0 || u.ID < before) {
			items = append(items, u)
		}
	}
	slices.SortFunc(items, func(a, b followUser) int {
		if a.ID > b.ID {
			return -1
		}
		if a.ID < b.ID {
			return 1
		}
		return 0
	})
	var next int64
	if len(items) > limit {
		items = items[:limit]
		next = items[len(items)-1].ID
	}
	return followVolumePage{items, next}
}
func (f *followVolumeFixture) check(t testing.TB, followers bool, before int64, limit int) {
	t.Helper()
	q := fmt.Sprintf("limit=%d", limit)
	if before > 0 {
		q += fmt.Sprintf("&before=%d", before)
	}
	w := f.get(f.owner, followers, q, f.token)
	if w.Code != 200 {
		t.Fatalf("followers=%v %s status=%d %s", followers, q, w.Code, w.Body.String())
	}
	if w.Header().Get("Cache-Control") != "no-store" {
		t.Fatal("cache control")
	}
	var page followVolumePage
	if err := json.Unmarshal(w.Body.Bytes(), &page); err != nil {
		t.Fatal(err)
	}
	a, _ := json.Marshal(page)
	b, _ := json.Marshal(f.expected(followers, before, limit))
	if string(a) != string(b) {
		t.Fatalf("followers=%v %s mismatch\ngot %s\nwant %s", followers, q, a, b)
	}
}
func (f *followVolumeFixture) checkProfile(t testing.TB, token string, viewer int64) {
	t.Helper()
	var ownerName string
	if err := f.db.QueryRow(context.Background(), "SELECT username FROM users WHERE id=$1", f.owner).Scan(&ownerName); err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	r := httptest.NewRequest("GET", "/api/users/profile", nil).WithContext(ctx)
	r.SetPathValue("username", ownerName)
	r.Header.Set("Authorization", "Bearer "+token)
	w := httptest.NewRecorder()
	authx.Middleware("follow-volume", http.HandlerFunc(f.s.getUserProfile)).ServeHTTP(w, r)
	if w.Code != 200 || w.Header().Get("Cache-Control") != "no-store" {
		t.Fatalf("profile %d %s", w.Code, w.Body.String())
	}
	var got struct {
		followProfileStats
		MutualFriendsCount *int64 `json:"mutualFriendsCount"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil {
		t.Fatal(err)
	}
	count := func(m map[int64]bool) int64 {
		var n int64
		for id := range m {
			if viewer == f.owner || !f.blocked[id] {
				n++
			}
		}
		return n
	}
	want := followProfileStats{FollowersCount: count(f.followsIn), FollowingCount: count(f.followsOut), IsFollowing: viewer == f.viewer}
	if got.followProfileStats != want {
		t.Fatalf("profile stats %+v want %+v", got.followProfileStats, want)
	}
	if viewer == f.owner && got.MutualFriendsCount != nil || viewer != f.owner && (got.MutualFriendsCount == nil || *got.MutualFriendsCount != 0) {
		t.Fatal("profile mutual count")
	}
}
func (f *followVolumeFixture) checkStats(t testing.TB, viewer int64) {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	got, err := f.s.followStats(ctx, f.owner, viewer)
	if err != nil {
		t.Fatal(err)
	}
	count := func(m map[int64]bool) int64 {
		var n int64
		for id := range m {
			if viewer == f.owner || !f.blocked[id] {
				n++
			}
		}
		return n
	}
	want := followProfileStats{FollowersCount: count(f.followsIn), FollowingCount: count(f.followsOut), IsFollowing: viewer == f.viewer}
	if got != want {
		t.Fatalf("stats %+v want %+v", got, want)
	}
}
func TestFollowVolumeIntegration(t *testing.T) {
	f := newFollowVolumeFixture(t, 12000, 5000)
	for range 8 {
		f.checkStats(t, f.viewer)
	}
	f.checkStats(t, f.owner)
	f.checkProfile(t, f.token, f.viewer)
	f.checkProfile(t, f.ownerToken, f.owner)
	for _, followers := range []bool{false, true} {
		t.Run(fmt.Sprint(followers), func(t *testing.T) {
			for _, before := range []int64{0, f.actors[6000].ID, f.actors[0].ID} {
				for _, limit := range []int{1, 20, 100} {
					f.check(t, followers, before, limit)
				}
			}
			for _, q := range []string{"limit=0", "limit=101", "before=-1", "before=abc"} {
				if w := f.get(f.owner, followers, q, f.token); w.Code != 400 {
					t.Fatal(q, w.Code)
				}
			}
			if w := f.get(f.owner+99999999, followers, "", f.token); w.Code != 404 {
				t.Fatal("missing owner", w.Code)
			}
		})
	}
	ctx := context.Background()
	for _, p := range [][2]int64{{f.viewer, f.owner}, {f.owner, f.viewer}} {
		if _, err := f.db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", p[0], p[1]); err != nil {
			t.Fatal(err)
		}
		for _, followers := range []bool{false, true} {
			if w := f.get(f.owner, followers, "", f.token); w.Code != 404 {
				t.Fatal("blocked owner", w.Code)
			}
		}
		if _, err := f.db.Exec(ctx, "DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", p[0], p[1]); err != nil {
			t.Fatal(err)
		}
	}
}
func BenchmarkFollowVolume(b *testing.B) {
	for _, tc := range []struct{ n, contacts int }{{100, 0}, {5000, 0}, {12000, 5000}} {
		b.Run(fmt.Sprintf("%d_%d", tc.n, tc.contacts), func(b *testing.B) {
			f := newFollowVolumeFixture(b, tc.n, tc.contacts)
			cases := []struct {
				name string
				call func() error
			}{{"stats", func() error { _, err := f.s.followStats(context.Background(), f.owner, f.viewer); return err }}}
			for _, followers := range []bool{false, true} {
				for _, before := range []int64{0, f.actors[tc.n/2].ID} {
					cases = append(cases, struct {
						name string
						call func() error
					}{fmt.Sprintf("follows=%v/before=%v", followers, before != 0), func() error {
						q := "limit=100"
						if before > 0 {
							q += fmt.Sprintf("&before=%d", before)
						}
						w := f.get(f.owner, followers, q, f.token)
						if w.Code != 200 {
							return fmt.Errorf("%d %s", w.Code, w.Body.String())
						}
						return nil
					}})
				}
			}
			for _, c := range cases {
				b.Run(c.name, func(b *testing.B) {
					for range 6 {
						if err := c.call(); err != nil {
							b.Fatal(err)
						}
					}
					lat := make([]int64, b.N)
					f.trace.queries.Store(0)
					b.ReportAllocs()
					b.ResetTimer()
					for i := range lat {
						start := time.Now()
						if err := c.call(); err != nil {
							b.Fatal(err)
						}
						lat[i] = time.Since(start).Nanoseconds()
					}
					b.StopTimer()
					slices.Sort(lat)
					b.ReportMetric(float64(f.trace.queries.Load())/float64(b.N), "sql-queries/op")
					for _, q := range []int{50, 95, 99} {
						b.ReportMetric(float64(lat[(q*b.N+99)/100-1]), fmt.Sprintf("p%d-ns", q))
					}
				})
			}
		})
	}
}
