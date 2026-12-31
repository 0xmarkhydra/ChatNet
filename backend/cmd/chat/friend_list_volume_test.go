package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"testing"
	"time"

	contactsdomain "chatnet/cmd/chat/internal/contacts"
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

type friendListVolumeFixture struct {
	db                                  *pgxpool.Pool
	s                                   *server
	qt                                  *conversationQueryTrace
	rt                                  *conversationRedisTrace
	owner                               int64
	token                               string
	wantAccepted, wantPending           []contactsdomain.FriendConnection
	wantAcceptedStore, wantPendingStore []friendRow
}

func isLocalFriendVolumeHost(host string) bool {
	return host == "localhost" || net.ParseIP(host).IsLoopback()
}

type friendVolumePresence struct {
	base, key, value string
}

// Atomically check both variants before claiming a key; never overwrite an
// existing fixture. Cleanup only successful claims, and only unchanged values.
func seedFriendVolumePresence(t testing.TB, rdb *redis.Client, entries []friendVolumePresence) error {
	t.Helper()
	ctx := context.Background()
	var owned []friendVolumePresence
	t.Cleanup(func() {
		for part := range slices.Chunk(owned, 250) {
			pipe := rdb.Pipeline()
			for _, item := range part {
				pipe.Eval(ctx, `if redis.call('GET',KEYS[1]) == ARGV[1] then return redis.call('DEL',KEYS[1]) end return 0`, []string{item.key}, item.value)
			}
			if _, err := pipe.Exec(ctx); err != nil {
				t.Error("cleanup owned friend volume presence:", err)
			}
		}
	})
	for part := range slices.Chunk(entries, 250) {
		pipe := rdb.Pipeline()
		claims := make([]*redis.Cmd, len(part))
		for i, item := range part {
			claims[i] = pipe.Eval(ctx, `if redis.call('EXISTS',KEYS[1],KEYS[2]) ~= 0 then return 0 end
redis.call('SET',KEYS[3],ARGV[1],'EX',3600)
return 1`, []string{item.base, item.base + ":offlineSince", item.key}, item.value)
		}
		_, err := pipe.Exec(ctx)
		for i, claim := range claims {
			if result, e := claim.Int(); e == nil && result == 1 {
				owned = append(owned, part[i])
			} else if err == nil {
				err = fmt.Errorf("friend volume presence key already occupied or claim failed")
			}
		}
		if err != nil {
			return err
		}
	}
	return nil
}

func newFriendListVolumeFixture(t testing.TB, n, unrelated int) *friendListVolumeFixture {
	t.Helper()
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
	// Reserve IDs in the same public sequence used by the non-isolated fixtures.
	// Never reserve against a remote or non-public database.
	host, _, err := net.SplitHostPort(addr)
	if err != nil || !isLocalFriendVolumeHost(host) || !isLocalFriendVolumeHost(cfg.ConnConfig.Host) {
		t.Fatal("friend volume fixtures require local PostgreSQL and Redis")
	}
	for _, fallback := range cfg.ConnConfig.Fallbacks {
		if !isLocalFriendVolumeHost(fallback.Host) {
			t.Fatal("friend volume fixtures require local PostgreSQL fallbacks")
		}
	}
	qt := &conversationQueryTrace{}
	ctx := context.Background()
	public, e := pgxpool.NewWithConfig(ctx, cfg)
	if e != nil {
		t.Fatal(e)
	}
	t.Cleanup(public.Close)
	var actualDB, schema string
	if e = public.QueryRow(ctx, "SELECT current_database(), current_schema()").Scan(&actualDB, &schema); e != nil || actualDB != cfg.ConnConfig.Database || schema != "public" {
		t.Fatal("friend volume fixture requires public test database")
	}
	if e = database.Migrate(ctx, public); e != nil {
		t.Fatal(e)
	}
	var sequence string
	if e = public.QueryRow(ctx, "SELECT pg_get_serial_sequence('public.users','id')").Scan(&sequence); e != nil || sequence != "public.users_id_seq" {
		t.Fatal("friend volume fixture requires public users ID sequence")
	}
	db := newChatVolumeFixturePool(t, qt)
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	t.Cleanup(func() { rdb.Close() })
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	rt := &conversationRedisTrace{}
	rdb.AddHook(rt)
	f := &friendListVolumeFixture{db: db, s: &server{db: db, redis: rdb}, qt: qt, rt: rt}
	prefix := fmt.Sprintf("flv_%d_", time.Now().UnixNano())
	rows, e := db.Query(ctx, `INSERT INTO users(id,email,username,password_hash,display_name,show_online_status)
 SELECT nextval('public.users_id_seq'::regclass),$1||i||'@example.invalid',$1||i,'!',$1||i,i%5<>0 FROM generate_series(1,$2::int)i RETURNING id,username,display_name,show_online_status`, prefix, 2*n+unrelated+1)
	if e != nil {
		t.Fatal(e)
	}
	type actor struct {
		id            int64
		name, display string
		show          bool
	}
	var users []actor
	for rows.Next() {
		var u actor
		if e = rows.Scan(&u.id, &u.name, &u.display, &u.show); e != nil {
			rows.Close()
			t.Fatal(e)
		}
		users = append(users, u)
	}
	rows.Close()
	if e = rows.Err(); e != nil || len(users) != 2*n+unrelated+1 {
		t.Fatalf("seed %d %v", len(users), e)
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
	owner := users[n]
	f.owner = owner.id
	f.token, e = authx.Sign("friend-list-volume", owner.id, owner.name, owner.display)
	if e != nil {
		t.Fatal(e)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	var lows, highs, requesters, blockers, blocked []int64
	var statuses []string
	var times []time.Time
	var model []friendRow
	var presence []friendVolumePresence
	pos := 0
	base := time.Unix(1700000000, 0).UTC()
	for _, u := range users[:2*n+1] {
		if u.id == owner.id {
			continue
		}
		i := pos
		pos++
		// Interleave accepted and pending so both canonical ID sides have both statuses.
		status := "accepted"
		if i%2 != 0 {
			status = "pending"
		}
		req := u.id
		if i%3 == 0 {
			req = owner.id
		}
		stamp := base.Add(-time.Duration(i) * time.Second)
		if status == "accepted" {
			stamp = base.Add(-time.Duration(i/4) * time.Second)
		}
		row := friendRow{FriendConnection: contactsdomain.FriendConnection{ID: u.id, Username: u.name, DisplayName: u.display, Status: status, UpdatedAt: stamp}, ShowOnline: u.show, RequestedBy: req}
		if i%13 == 0 {
			row.BlockedByMe = true
			blockers = append(blockers, owner.id)
			blocked = append(blocked, u.id)
		}
		if i%17 == 0 {
			row.BlockedByOther = true
			blockers = append(blockers, u.id)
			blocked = append(blocked, owner.id)
		}
		lows = append(lows, min(owner.id, u.id))
		highs = append(highs, max(owner.id, u.id))
		requesters = append(requesters, req)
		statuses = append(statuses, status)
		times = append(times, stamp)
		model = append(model, row)
		key := presenceKey(u.id)
		value := "fixture"
		if i%3 != 0 {
			key += ":offlineSince"
			value = "1700000000"
			if i%3 == 2 {
				value = "invalid"
			}
		}
		presence = append(presence, friendVolumePresence{presenceKey(u.id), key, value})
	}
	if e = seedFriendVolumePresence(t, rdb, presence); e != nil {
		t.Fatal(e)
	}
	for i := 0; i < len(lows); i += 500 {
		end := min(i+500, len(lows))
		exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status,updated_at) SELECT * FROM unnest($1::bigint[],$2::bigint[],$3::bigint[],$4::text[],$5::timestamptz[])", lows[i:end], highs[i:end], requesters[i:end], statuses[i:end], times[i:end])
	}
	for i, u := range users[2*n+1:] {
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
	// Pair adjacent accepted and pending actors with a visible accepted mutual.
	// Compute counts independently from the seeded graph (no target-target blocks).
	counts := map[int64]int64{}
	var edgeA, edgeB []int64
	for i := 0; i+2 < len(model); i += 4 {
		a, b := model[i], model[i+2] // both accepted
		edgeA, edgeB = append(edgeA, a.ID), append(edgeB, b.ID)
		if !a.BlockedByMe && !a.BlockedByOther && !b.BlockedByMe && !b.BlockedByOther {
			counts[a.ID]++
			counts[b.ID]++
		}
		if i+1 < len(model) {
			p := model[i+1]
			edgeA, edgeB = append(edgeA, a.ID), append(edgeB, p.ID)
			if !a.BlockedByMe && !a.BlockedByOther && !p.BlockedByMe && !p.BlockedByOther {
				counts[p.ID]++
			}
		}
	}
	for i := 0; i < len(edgeA); i += 500 {
		end := min(i+500, len(edgeA))
		exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) SELECT LEAST(a,b),GREATEST(a,b),a,'accepted' FROM unnest($1::bigint[],$2::bigint[]) AS edges(a,b)", edgeA[i:end], edgeB[i:end])
	}
	for i, row := range model {
		blocked := row.BlockedByMe || row.BlockedByOther
		if row.Status == "pending" && blocked {
			continue
		}
		item := row.FriendConnection
		if row.Status == "accepted" {
			row.RequestedBy = 0
			f.wantAcceptedStore = append(f.wantAcceptedStore, row)
		} else {
			f.wantPendingStore = append(f.wantPendingStore, row)
			item.Direction = "incoming"
			if row.RequestedBy == owner.id {
				item.Direction = "outgoing"
			}
		}
		if !blocked {
			count := counts[row.ID]
			item.MutualFriendsCount = &count
		}
		if !blocked && row.ShowOnline {
			item.Online = i%3 == 0
			if i%3 == 1 {
				item.OfflineSince = 1700000000
			}
		}
		if row.Status == "accepted" {
			f.wantAccepted = append(f.wantAccepted, item)
		} else {
			f.wantPending = append(f.wantPending, item)
		}
	}
	cmp := func(a, b contactsdomain.FriendConnection) int {
		if a.UpdatedAt.After(b.UpdatedAt) {
			return -1
		}
		if a.UpdatedAt.Before(b.UpdatedAt) {
			return 1
		}
		return strings.Compare(a.Username, b.Username)
	}
	slices.SortFunc(f.wantAccepted, cmp)
	slices.SortFunc(f.wantPending, cmp)
	slices.SortFunc(f.wantAcceptedStore, func(a, b friendRow) int { return cmp(a.FriendConnection, b.FriendConnection) })
	slices.SortFunc(f.wantPendingStore, func(a, b friendRow) int { return cmp(a.FriendConnection, b.FriendConnection) })
	exec("ANALYZE users; ANALYZE friend_connections; ANALYZE user_blocks")
	return f
}
func (f *friendListVolumeFixture) get(pending bool) *httptest.ResponseRecorder {
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	r := httptest.NewRequest("GET", "/api/friends", nil).WithContext(ctx)
	r.Header.Set("Authorization", "Bearer "+f.token)
	w := httptest.NewRecorder()
	h := f.s.listFriends
	if pending {
		h = f.s.listFriendRequests
	}
	authx.Middleware("friend-list-volume", http.HandlerFunc(h)).ServeHTTP(w, r)
	return w
}
func (f *friendListVolumeFixture) check(t testing.TB, pending bool) {
	t.Helper()
	w := f.get(pending)
	if w.Code != 200 {
		t.Fatal(w.Code, w.Body.String())
	}
	var got []contactsdomain.FriendConnection
	if e := json.Unmarshal(w.Body.Bytes(), &got); e != nil {
		t.Fatal(e)
	}
	want := f.wantAccepted
	if pending {
		want = f.wantPending
	}
	if len(got) != len(want) {
		t.Fatalf("pending=%v len=%d want %d", pending, len(got), len(want))
	}
	for i, x := range want {
		// JSON keeps the zone it was written in; compare instants, not the local offset.
		got[i].UpdatedAt, x.UpdatedAt = got[i].UpdatedAt.UTC(), x.UpdatedAt.UTC()
		a, _ := json.Marshal(got[i])
		b, _ := json.Marshal(x)
		if string(a) != string(b) {
			t.Fatalf("pending=%v row %d got %s want %s", pending, i, a, b)
		}
	}
}
func TestFriendListVolumeIntegration(t *testing.T) {
	f := newFriendListVolumeFixture(t, 5000, 5000)
	for range 7 {
		f.check(t, false)
		f.check(t, true)
	}
	// Verify both query paths at and just above the normal pagination cap.
	for _, n := range []int{1, 100, 101, 128, 512, len(f.wantAccepted)} {
		page := make([]int64, n)
		want := map[int64]int64{}
		for i, u := range f.wantAccepted[:n] {
			page[i] = u.ID
			if u.MutualFriendsCount != nil {
				want[u.ID] = *u.MutualFriendsCount
			}
		}
		got, e := database.MutualFriendsCounts(context.Background(), f.db, f.owner, page)
		if e != nil || len(got) != len(want) {
			t.Fatalf("page %d count mismatch %v", n, e)
		}
		for id, v := range want {
			if got[id] == nil || *got[id] != v {
				t.Fatalf("page %d count mismatch for %d", n, id)
			}
		}
	}
}
func TestFriendVolumeFixtureIsolation(t *testing.T) {
	ctx := context.Background()
	first := newFriendListVolumeFixture(t, 10, 2)
	first.check(t, false)
	first.check(t, true)
	public, err := pgxpool.New(ctx, os.Getenv("CHATNET_TEST_DATABASE_URL"))
	if err != nil {
		t.Fatal(err)
	}
	defer public.Close()
	name := "flv_isolation_" + strings.ReplaceAll(uuid.NewString(), "-", "")
	var unrelated int64
	if err := public.QueryRow(ctx, "INSERT INTO public.users(email,username,password_hash,display_name) VALUES($1||'@example.invalid',$1,'!',$1) RETURNING id", name).Scan(&unrelated); err != nil {
		t.Fatal(err)
	}
	defer func() {
		if _, err := public.Exec(ctx, "DELETE FROM public.users WHERE id=$1", unrelated); err != nil {
			t.Error(err)
		}
	}()
	rdb := first.s.redis
	key := presenceKey(unrelated)
	if err := seedFriendVolumePresence(t, rdb, []friendVolumePresence{{key, key, "unrelated"}}); err != nil {
		t.Fatal(err)
	}
	var spareID int64
	if err := public.QueryRow(ctx, "SELECT nextval('public.users_id_seq'::regclass)").Scan(&spareID); err != nil {
		t.Fatal(err)
	}
	spare := presenceKey(spareID)
	var secondKey string
	t.Run("second fixture", func(t *testing.T) {
		second := newFriendListVolumeFixture(t, 10, 2)
		second.check(t, false)
		second.check(t, true)
		var minID, maxID int64
		if err := first.db.QueryRow(ctx, "SELECT max(id) FROM users").Scan(&maxID); err != nil {
			t.Fatal(err)
		}
		if err := second.db.QueryRow(ctx, "SELECT min(id) FROM users").Scan(&minID); err != nil || minID <= max(maxID, unrelated) {
			t.Fatal("friend volume user IDs overlap", err)
		}
		secondKey = presenceKey(minID)
		if got, err := rdb.Get(ctx, secondKey).Result(); err != nil || got != "fixture" {
			t.Fatal("second fixture failed to claim presence", err)
		}
		if err := seedFriendVolumePresence(t, rdb, []friendVolumePresence{{key, key + ":offlineSince", "collision"}}); err == nil {
			t.Fatal("occupied presence key accepted")
		}
	})
	if n, err := rdb.Exists(ctx, spare, spare+":offlineSince").Result(); err != nil || n != 0 {
		t.Fatal("partial claim not cleaned", err)
	}
	if n, err := rdb.Exists(ctx, secondKey, secondKey+":offlineSince").Result(); err != nil || n != 0 {
		t.Fatal("second fixture presence not removed", err)
	}
	if got, err := rdb.Get(ctx, key).Result(); err != nil || got != "unrelated" {
		t.Fatal("unrelated presence overwritten or removed", err)
	}
	if n, err := rdb.Exists(ctx, key+":offlineSince").Result(); err != nil || n != 0 {
		t.Fatal("occupied presence alternate key written", err)
	}
	first.check(t, false)
	first.check(t, true)
	var count int
	if err := public.QueryRow(ctx, "SELECT count(*) FROM public.users WHERE id=$1 AND username=$2", unrelated, name).Scan(&count); err != nil || count != 1 {
		t.Fatal("unrelated public user removed", err)
	}
}

func BenchmarkFriendListVolume(b *testing.B) {
	for _, tc := range []struct{ n, unrelated int }{{100, 0}, {5000, 0}, {5000, 5000}} {
		b.Run(fmt.Sprintf("%d_%d", tc.n, tc.unrelated), func(b *testing.B) {
			f := newFriendListVolumeFixture(b, tc.n, tc.unrelated)
			for _, pending := range []bool{false, true} {
				for _, store := range []bool{false, true} {
					b.Run(fmt.Sprintf("pending=%v/store=%v", pending, store), func(b *testing.B) {
						call := func() {
							if store {
								var e error
								if pending {
									_, e = f.s.friends().pending(context.Background(), f.owner)
								} else {
									_, e = f.s.friends().accepted(context.Background(), f.owner)
								}
								if e != nil {
									b.Fatal(e)
								}
							} else {
								w := f.get(pending)
								if w.Code != 200 {
									b.Fatal(w.Code, w.Body.String())
								}
							}
						}
						for range 6 {
							call()
						}
						lat := make([]int64, b.N)
						f.qt.queries.Store(0)
						f.rt.trips.Store(0)
						f.rt.commands.Store(0)
						b.ReportAllocs()
						b.ResetTimer()
						for i := range lat {
							start := time.Now()
							call()
							lat[i] = time.Since(start).Nanoseconds()
						}
						b.StopTimer()
						slices.Sort(lat)
						b.ReportMetric(float64(f.qt.queries.Load())/float64(b.N), "sql-queries/op")
						b.ReportMetric(float64(f.rt.trips.Load())/float64(b.N), "redis-trips/op")
						b.ReportMetric(float64(f.rt.commands.Load())/float64(b.N), "redis-commands/op")
						for _, q := range []int{50, 95, 99} {
							b.ReportMetric(float64(lat[(q*b.N+99)/100-1]), fmt.Sprintf("p%d-ns", q))
						}
					})
				}
			}
		})
	}
}
