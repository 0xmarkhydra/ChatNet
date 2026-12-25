package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
)

type profileFriendVolumeFixture struct {
	db                            *pgxpool.Pool
	s                             *server
	trace                         *conversationQueryTrace
	owner, reader                 int64
	name, ownerToken, readerToken string
	wantFriends                   int64
	wantMutual                    int64
}

func newProfileFriendVolumeFixture(t testing.TB, n, unrelated int) *profileFriendVolumeFixture {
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
	f := &profileFriendVolumeFixture{db: db, s: &server{db: db}, trace: trace}
	prefix := fmt.Sprintf("pfv_%d_", time.Now().UnixNano())
	rows, err := db.Query(ctx, `INSERT INTO users(email,username,password_hash,display_name)
 SELECT $1||i||'@example.invalid',$1||i,'!',$1||i FROM generate_series(1,$2::int)i RETURNING id,username`, prefix, n+unrelated+2)
	if err != nil {
		t.Fatal(err)
	}
	type actor struct {
		id   int64
		name string
	}
	var users []actor
	for rows.Next() {
		var u actor
		if err = rows.Scan(&u.id, &u.name); err != nil {
			rows.Close()
			t.Fatal(err)
		}
		users = append(users, u)
	}
	rows.Close()
	if err = rows.Err(); err != nil || len(users) != n+unrelated+2 {
		t.Fatalf("seed %d %v", len(users), err)
	}
	slices.SortFunc(users, func(a, b actor) int {
		if a.id < b.id {
			return -1
		}
		if a.id > b.id {
			return 1
		}
		return 0
	})
	ids := make([]int64, len(users))
	for i, u := range users {
		ids[i] = u.id
	}
	t.Cleanup(func() {
		for part := range slices.Chunk(ids, 250) {
			if _, e := db.Exec(context.Background(), "DELETE FROM users WHERE id=ANY($1::bigint[])", part); e != nil {
				t.Error(e)
			}
		}
	})
	owner := users[n/2+1]
	reader := users[0]
	f.owner, f.reader, f.name = owner.id, reader.id, owner.name
	f.ownerToken, err = authx.Sign("profile-friend-volume", owner.id, owner.name, owner.name)
	if err != nil {
		t.Fatal(err)
	}
	f.readerToken, err = authx.Sign("profile-friend-volume", reader.id, reader.name, reader.name)
	if err != nil {
		t.Fatal(err)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	var lows, highs, requesters, blockers, blocked []int64
	var statuses []string
	var mutual []int64
	var pos int
	for _, u := range users[1 : n+2] {
		if u.id == owner.id {
			continue
		}
		i := pos
		pos++
		status := "accepted"
		if i%7 == 0 {
			status = "pending"
		}
		lows = append(lows, min(owner.id, u.id))
		highs = append(highs, max(owner.id, u.id))
		requester := owner.id
		if i%2 == 0 {
			requester = u.id
		}
		requesters = append(requesters, requester)
		statuses = append(statuses, status)
		hidden := i%13 == 0
		if hidden {
			a, b := owner.id, u.id
			if i%2 == 0 {
				a, b = b, a
			}
			blockers = append(blockers, a)
			blocked = append(blocked, b)
		} else if status == "accepted" {
			f.wantFriends++
		}
		// Reader's independent mutual edges and one block that must affect only
		// mutual count, not the target's owner-side friend count.
		if i%29 == 1 {
			mutual = append(mutual, u.id)
			if !hidden && status == "accepted" && len(mutual)%5 != 0 {
				f.wantMutual++
			}
			if len(mutual)%5 == 0 {
				blockers = append(blockers, reader.id)
				blocked = append(blocked, u.id)
			}
		}
	}
	for i := 0; i < len(lows); i += 500 {
		end := min(i+500, len(lows))
		exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) SELECT * FROM unnest($1::bigint[],$2::bigint[],$3::bigint[],$4::text[])", lows[i:end], highs[i:end], requesters[i:end], statuses[i:end])
	}
	exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) SELECT LEAST($1::bigint,id),GREATEST($1::bigint,id),$1,'accepted' FROM unnest($2::bigint[]) AS u(id)", reader.id, mutual)
	for i, u := range users[n+2:] {
		a, b := owner.id, u.id
		if i%2 == 0 {
			a, b = b, a
		}
		blockers = append(blockers, a)
		blocked = append(blocked, b)
	}
	for i := 0; i < len(blockers); i += 100 {
		end := min(i+100, len(blockers))
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) SELECT * FROM unnest($1::bigint[],$2::bigint[])", blockers[i:end], blocked[i:end])
	}
	exec("INSERT INTO user_follows(follower_id,followed_id) VALUES($1,$2)", reader.id, owner.id)
	exec("ANALYZE users; ANALYZE friend_connections; ANALYZE user_blocks; ANALYZE user_follows")
	return f
}
func (f *profileFriendVolumeFixture) get(self bool) *httptest.ResponseRecorder {
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	r := httptest.NewRequest("GET", "/api/users/profile", nil).WithContext(ctx)
	r.SetPathValue("username", f.name)
	token := f.readerToken
	if self {
		token = f.ownerToken
	}
	r.Header.Set("Authorization", "Bearer "+token)
	w := httptest.NewRecorder()
	authx.Middleware("profile-friend-volume", http.HandlerFunc(f.s.getUserProfile)).ServeHTTP(w, r)
	return w
}
func (f *profileFriendVolumeFixture) check(t testing.TB, self bool) {
	t.Helper()
	w := f.get(self)
	if w.Code != 200 || w.Header().Get("Cache-Control") != "no-store" {
		t.Fatalf("profile %d %s", w.Code, w.Body.String())
	}
	var got struct {
		ID                 int64  `json:"id"`
		FriendCount        int64  `json:"friendCount"`
		MutualFriendsCount *int64 `json:"mutualFriendsCount"`
		followProfileStats
	}
	if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil {
		t.Fatal(err)
	}
	if got.ID != f.owner || got.FriendCount != f.wantFriends {
		t.Fatalf("friend count %d want %d", got.FriendCount, f.wantFriends)
	}
	if self {
		if got.MutualFriendsCount != nil {
			t.Fatal("self mutual should be omitted")
		}
	} else if got.MutualFriendsCount == nil || *got.MutualFriendsCount != f.wantMutual {
		t.Fatalf("mutual mismatch want %d got %v", f.wantMutual, got.MutualFriendsCount)
	}
	if got.followProfileStats != (followProfileStats{FollowersCount: 1, IsFollowing: !self}) {
		t.Fatalf("follow stats %+v", got.followProfileStats)
	}
}
func TestProfileFriendVolumeIntegration(t *testing.T) {
	f := newProfileFriendVolumeFixture(t, 5000, 5000)
	for range 8 {
		f.check(t, false)
	}
	f.check(t, true)
	ctx := context.Background()
	for _, p := range [][2]int64{{f.reader, f.owner}, {f.owner, f.reader}} {
		if _, err := f.db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", p[0], p[1]); err != nil {
			t.Fatal(err)
		}
		if w := f.get(false); w.Code != 404 {
			t.Fatalf("blocked owner %d", w.Code)
		}
		if _, err := f.db.Exec(ctx, "DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", p[0], p[1]); err != nil {
			t.Fatal(err)
		}
	}
}
func BenchmarkProfileFriendVolume(b *testing.B) {
	for _, tc := range []struct{ n, unrelated int }{{100, 0}, {5000, 0}, {5000, 5000}} {
		b.Run(fmt.Sprintf("%d_%d", tc.n, tc.unrelated), func(b *testing.B) {
			f := newProfileFriendVolumeFixture(b, tc.n, tc.unrelated)
			for _, self := range []bool{false, true} {
				b.Run(fmt.Sprintf("self=%v", self), func(b *testing.B) {
					for range 6 {
						f.check(b, self)
					}
					lat := make([]int64, b.N)
					f.trace.queries.Store(0)
					b.ReportAllocs()
					b.ResetTimer()
					for i := range lat {
						start := time.Now()
						w := f.get(self)
						lat[i] = time.Since(start).Nanoseconds()
						if w.Code != 200 {
							b.Fatal(w.Code, w.Body.String())
						}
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
