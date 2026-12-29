package database

import (
	"context"
	"errors"
	"fmt"
	"math/rand"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

type graphFixture struct {
	friends [][]bool
	pending [][]bool
	blocks  [][]bool
}

func newGraphFixture(n int) graphFixture {
	matrix := func() [][]bool {
		m := make([][]bool, n)
		for i := range m {
			m[i] = make([]bool, n)
		}
		return m
	}
	return graphFixture{matrix(), matrix(), matrix()}
}

func (g graphFixture) blocked(a, b int) bool {
	return g.blocks[a][b] || g.blocks[b][a]
}

// Independent set-intersection oracle: pending edges do not count, and
// each of the three sides of a friendship triangle must be unblocked.
func (g graphFixture) expected(ids []int64, viewer int) map[int64]int64 {
	want := make(map[int64]int64, len(ids))
	for target, targetID := range ids {
		if target == viewer || g.blocked(viewer, target) {
			continue
		}
		var count int64
		for mutual := range ids {
			if g.friends[viewer][mutual] && g.friends[target][mutual] &&
				!g.blocked(viewer, mutual) && !g.blocked(target, mutual) {
				count++
			}
		}
		want[targetID] = count
	}
	return want
}

func TestMutualFriendsGraphOracleIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("disposable PostgreSQL database required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") && cfg.ConnConfig.Database != "chatnet_it" {
		t.Fatal("disposable test_* or CI chatnet_it database required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 120*time.Second)
	defer cancel()
	db, err := Open(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	tx, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(context.Background())
	ids := make([]int64, 8)
	prefix := fmt.Sprintf("mf_graph_oracle_%d_", time.Now().UnixNano())
	for i := range ids {
		name := fmt.Sprintf("%s%d", prefix, i)
		if err = tx.QueryRow(ctx, "INSERT INTO users(email,username,display_name,password_hash) VALUES($1,$2,$2,'!') RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
	}
	graphs, comparisons := 0, 0
	check := func(label string, g graphFixture) {
		t.Helper()
		n := len(g.friends)
		active := ids[:n]
		// Reuse the same private transaction and accounts; batch only fixture writes.
		var batch pgx.Batch
		batch.Queue("DELETE FROM friend_connections WHERE user_low=ANY($1::bigint[]) AND user_high=ANY($1::bigint[])", ids)
		batch.Queue("DELETE FROM user_blocks WHERE blocker_id=ANY($1::bigint[]) AND blocked_id=ANY($1::bigint[])", ids)
		var lows, highs, requesters []int64
		var statuses []string
		for i := range active {
			for j := i + 1; j < n; j++ {
				status := ""
				switch {
				case g.friends[i][j]:
					status = "accepted"
				case g.pending[i][j]:
					status = "pending"
				}
				if status != "" {
					lows = append(lows, active[i])
					highs = append(highs, active[j])
					requester := active[i]
					if (i+j)%2 != 0 {
						requester = active[j]
					}
					requesters = append(requesters, requester)
					statuses = append(statuses, status)
				}
			}
		}
		if len(lows) > 0 {
			batch.Queue("INSERT INTO friend_connections(user_low,user_high,requested_by,status) SELECT * FROM unnest($1::bigint[],$2::bigint[],$3::bigint[],$4::text[])", lows, highs, requesters, statuses)
		}
		var blockers, blocked []int64
		for i := range active {
			for j := range active {
				if g.blocks[i][j] {
					blockers = append(blockers, active[i])
					blocked = append(blocked, active[j])
				}
			}
		}
		if len(blockers) > 0 {
			batch.Queue("INSERT INTO user_blocks(blocker_id,blocked_id) SELECT * FROM unnest($1::bigint[],$2::bigint[])", blockers, blocked)
		}
		if err := tx.SendBatch(ctx, &batch).Close(); err != nil {
			t.Fatal(err)
		}
		page := make([]int64, 0, 2*n+3)
		page = append(page, 0, -1)
		for i := n - 1; i >= 0; i-- {
			page = append(page, active[i], active[i])
		}
		for i, id := range active {
			got, err := MutualFriendsCounts(ctx, tx, id, page)
			if err != nil {
				t.Fatalf("%s viewer %d: %v", label, i, err)
			}
			want := g.expected(active, i)
			if len(got) != len(want) {
				t.Fatalf("%s viewer %d: got %d targets, want %d", label, i, len(got), len(want))
			}
			for target, count := range want {
				if got[target] == nil || *got[target] != count {
					t.Fatalf("%s viewer %d target %d: count mismatch, expected %d", label, i, target, count)
				}
			}
			comparisons++
		}
		graphs++
	}
	// All 3^3 edge-state combinations and 2^6 directed block combinations.
	pairs := [][2]int{{0, 1}, {0, 2}, {1, 2}}
	directions := [][2]int{{0, 1}, {1, 0}, {0, 2}, {2, 0}, {1, 2}, {2, 1}}
	for edgeCode := 0; edgeCode < 27; edgeCode++ {
		for mask := 0; mask < 64; mask++ {
			g := newGraphFixture(3)
			value := edgeCode
			for _, p := range pairs {
				switch value % 3 {
				case 1:
					g.pending[p[0]][p[1]], g.pending[p[1]][p[0]] = true, true
				case 2:
					g.friends[p[0]][p[1]], g.friends[p[1]][p[0]] = true, true
				}
				value /= 3
			}
			for bit, p := range directions {
				g.blocks[p[0]][p[1]] = mask&(1<<bit) != 0
			}
			check(fmt.Sprintf("triangle/%d/%d", edgeCode, mask), g)
		}
	}
	// Larger graphs exercise counts >1 and distinct zero results.
	rng := rand.New(rand.NewSource(20261225))
	for run := 0; run < 96; run++ {
		g := newGraphFixture(len(ids))
		for i := range ids {
			for j := i + 1; j < len(ids); j++ {
				switch rng.Intn(3) {
				case 1:
					g.pending[i][j], g.pending[j][i] = true, true
				case 2:
					g.friends[i][j], g.friends[j][i] = true, true
				}
			}
			for j := range ids {
				if i != j {
					g.blocks[i][j] = rng.Intn(8) == 0
				}
			}
		}
		check(fmt.Sprintf("random/%d", run), g)
	}
	empty := newGraphFixture(len(ids))
	check("empty", empty)
	dense := newGraphFixture(len(ids))
	for i := range ids {
		for j := range ids {
			if i != j {
				dense.friends[i][j] = true
			}
		}
	}
	check("dense", dense)
	dense.blocks[1][0] = true
	dense.blocks[2][3] = true
	check("dense-after-block", dense)
	want := dense.expected(ids, 0)
	got, err := MutualFriendsCounts(ctx, tx, ids[0], []int64{ids[0], ids[1], ids[2], ids[2], ids[3], 0, -1})
	if err != nil || len(got) != 2 || got[ids[2]] == nil || got[ids[3]] == nil || *got[ids[2]] != want[ids[2]] || *got[ids[3]] != want[ids[3]] {
		t.Fatalf("subset returned unexpected result: %v", err)
	}
	comparisons++
	t.Logf("Compared %d graph states and %d viewer pages to the independent oracle", graphs, comparisons)
}

type mutualQueryFunc func(context.Context, string, ...any) (pgx.Rows, error)

func (f mutualQueryFunc) Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error) {
	return f(ctx, sql, args...)
}

type mutualTestRows struct {
	pgx.Rows
	next, closed     bool
	scanErr, rowsErr error
}

func (r *mutualTestRows) Next() bool {
	if r.next {
		r.next = false
		return true
	}
	return false
}
func (r *mutualTestRows) Scan(dest ...any) error {
	if r.scanErr != nil {
		return r.scanErr
	}
	*dest[0].(*int64) = 10
	*dest[1].(*int64) = 2
	return nil
}
func (r *mutualTestRows) Err() error { return r.rowsErr }
func (r *mutualTestRows) Close()     { r.closed = true }

func TestMutualFriendsQueryErrors(t *testing.T) {
	ctx := context.Background()
	sentinel := errors.New("fixture query failure")
	t.Run("empty page never queries", func(t *testing.T) {
		got, err := MutualFriendsCounts(ctx, mutualQueryFunc(func(context.Context, string, ...any) (pgx.Rows, error) {
			t.Fatal("unexpected query")
			return nil, nil
		}), 1, nil)
		if err != nil || got == nil || len(got) != 0 {
			t.Fatalf("invalid empty result: %v %v", got, err)
		}
	})
	t.Run("query error", func(t *testing.T) {
		got, err := MutualFriendsCounts(ctx, mutualQueryFunc(func(context.Context, string, ...any) (pgx.Rows, error) { return nil, sentinel }), 1, []int64{10})
		if got != nil || !errors.Is(err, sentinel) {
			t.Fatalf("invalid query result: %v %v", got, err)
		}
	})
	for _, tc := range []struct {
		name             string
		scanErr, rowsErr error
	}{
		{"scan failure", sentinel, nil}, {"rows failure after partial data", nil, sentinel}, {"success", nil, nil},
	} {
		t.Run(tc.name, func(t *testing.T) {
			rows := &mutualTestRows{next: true, scanErr: tc.scanErr, rowsErr: tc.rowsErr}
			got, err := MutualFriendsCounts(ctx, mutualQueryFunc(func(context.Context, string, ...any) (pgx.Rows, error) { return rows, nil }), 1, []int64{10})
			if !rows.closed {
				t.Fatal("rows not closed")
			}
			if tc.scanErr != nil || tc.rowsErr != nil {
				if got != nil || !errors.Is(err, sentinel) {
					t.Fatalf("partial result leaked: %v %v", got, err)
				}
			} else if err != nil || len(got) != 1 || got[10] == nil || *got[10] != 2 {
				t.Fatalf("unexpected success: %v %v", got, err)
			}
		})
	}
}

func TestMutualFriendsPageQueryBoundary(t *testing.T) {
	for _, n := range []int{1, 100, 101, 5000} {
		t.Run(fmt.Sprint(n), func(t *testing.T) {
			page := make([]int64, n)
			for i := range page {
				page[i] = int64(i + 10)
			}
			rows := &mutualTestRows{}
			got, err := MutualFriendsCounts(context.Background(), mutualQueryFunc(func(_ context.Context, query string, args ...any) (pgx.Rows, error) {
				want := MutualFriendsSQL
				if n > 100 {
					want = mutualFriendsLargePageSQL
				}
				if query != want {
					t.Fatal("unexpected query shape")
				}
				if len(args) != 2 || len(args[0].([]int64)) != n || args[1].(int64) != 1 {
					t.Fatal("unexpected args")
				}
				return rows, nil
			}), 1, page)
			if err != nil || len(got) != 0 || !rows.closed {
				t.Fatal("invalid empty result", err)
			}
		})
	}
}
