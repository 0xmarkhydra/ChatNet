package main

import (
	"context"
	"fmt"
	"slices"
	"testing"
	"time"

	"chatnet/internal/database"
)

type mutualVolumeFixture struct {
	*reactionVolumeFixture
	page []int64
	want map[int64]int64
}

// Use the reaction fixture's accepted contacts and independently build a
// deterministic intersection with the selected targets.
func newMutualVolumeFixture(t testing.TB, contacts, perTarget int) *mutualVolumeFixture {
	t.Helper()
	return newMutualVolumeFixtureForTargets(t, contacts, perTarget, 50)
}

func newMutualVolumeFixtureForTargets(t testing.TB, contacts, perTarget, targetLimit int) *mutualVolumeFixture {
	t.Helper()
	f := &mutualVolumeFixture{reactionVolumeFixture: newReactionVolumeFixture(t, max(100, targetLimit*2), contacts), want: map[int64]int64{}}
	ctx := context.Background()
	var eligible []int64
	rows, err := f.db.Query(ctx, `SELECT CASE WHEN user_low=$1 THEN user_high ELSE user_low END AS id FROM friend_connections WHERE status='accepted' AND (user_low=$1 OR user_high=$1) ORDER BY id`, f.viewer)
	if err != nil {
		t.Fatal(err)
	}
	for rows.Next() {
		var id int64
		if err = rows.Scan(&id); err != nil {
			rows.Close()
			t.Fatal(err)
		}
		if id != f.owner {
			eligible = append(eligible, id)
		}
	}
	rows.Close()
	if err = rows.Err(); err != nil {
		t.Fatal(err)
	}
	if len(eligible) != contacts {
		t.Fatalf("contacts %d want %d", len(eligible), contacts)
	}
	if perTarget > contacts {
		t.Fatal("invalid fixture")
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := f.db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	var lows, highs, requesters []int64
	var statuses []string
	var blockers, blocked []int64
	var targetCount int
	for _, actor := range f.users {
		if actor.UserID == f.viewer || f.blocked[actor.UserID] {
			continue
		}
		if targetCount == targetLimit {
			break
		}
		targetCount++
		target := actor.UserID
		f.page = append(f.page, target)
		f.want[target] = *actor.MutualFriendsCount
		for i := range perTarget {
			friend := eligible[(i+(targetCount-1)*7)%contacts]
			status := "accepted"
			if i%13 == 0 {
				status = "pending"
			}
			lows = append(lows, min(target, friend))
			highs = append(highs, max(target, friend))
			requester := target
			if i%2 == 0 {
				requester = friend
			}
			requesters = append(requesters, requester)
			statuses = append(statuses, status)
			if i%17 == 0 {
				a, b := target, friend
				if i%2 == 0 {
					a, b = b, a
				}
				blockers = append(blockers, a)
				blocked = append(blocked, b)
			} else if status == "accepted" {
				f.want[target]++
			}
		}
	}
	for i := 0; i < len(lows); i += 500 {
		end := min(i+500, len(lows))
		exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) SELECT * FROM unnest($1::bigint[],$2::bigint[],$3::bigint[],$4::text[])", lows[i:end], highs[i:end], requesters[i:end], statuses[i:end])
	}
	for i := 0; i < len(blockers); i += 100 {
		end := min(i+100, len(blockers))
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) SELECT * FROM unnest($1::bigint[],$2::bigint[])", blockers[i:end], blocked[i:end])
	}
	// A viewer-to-mutual block also removes the triangle, including existing
	// target edges. Select distinct friends by ID from the known fixture.
	if perTarget > 0 {
		for k := range min(10, len(eligible)) {
			friend := eligible[k]
			if k%2 == 0 {
				exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", f.viewer, friend)
			} else {
				exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", friend, f.viewer)
			}
			for targetIndex, target := range f.page {
				for i := range perTarget {
					if eligible[(i+targetIndex*7)%contacts] == friend && i%13 != 0 && i%17 != 0 {
						f.want[target]--
					}
				}
			}
		}
	}
	// Duplicate, self, nonpositive, and blocked target inputs do not add rows.
	f.page = append(f.page, 0, -1, f.viewer, f.page[0])
	for _, x := range f.users {
		if f.blocked[x.UserID] {
			f.page = append(f.page, x.UserID)
			break
		}
	}
	exec("ANALYZE friend_connections; ANALYZE user_blocks")
	return f
}
func (f *mutualVolumeFixture) check(t testing.TB) {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	got, err := database.MutualFriendsCounts(ctx, f.db, f.viewer, f.page)
	if err != nil {
		t.Fatal(err)
	}
	if len(got) != len(f.want) {
		t.Fatalf("got %d counts want %d", len(got), len(f.want))
	}
	for id, want := range f.want {
		if got[id] == nil || *got[id] != want {
			t.Fatalf("target %d differs want %d got %v", id, want, got[id])
		}
	}
}

func TestMutualFriendsDenseVolumeIntegration(t *testing.T) {
	f := newMutualVolumeFixture(t, 5000, 120)
	for range 8 {
		f.check(t)
	} // warm prepared execution, including generic plans
	// Compare real reaction payloads too.
	for i := range f.users {
		if n, ok := f.want[f.users[i].UserID]; ok {
			count := n
			f.users[i].MutualFriendsCount = &count
		}
	}
	for _, comment := range []bool{false, true} {
		f.reactionVolumeFixture.check(t, comment, "", 0)
	}
}

// High-overlap pages exercise the plan shape that sparse candidate probes
// can regress. The independent fixture also includes pending/block exclusions.
func TestMutualFriendsHighOverlapIntegration(t *testing.T) {
	for _, tc := range []struct{ perTarget, targets int }{{1000, 50}, {5000, 5}, {120, 150}} {
		t.Run(fmt.Sprintf("%d_%d", tc.perTarget, tc.targets), func(t *testing.T) {
			f := newMutualVolumeFixtureForTargets(t, 5000, tc.perTarget, tc.targets)
			for range 8 {
				f.check(t)
			}
			for _, id := range f.page[:tc.targets] {
				got, err := database.MutualFriendsCounts(context.Background(), f.db, f.viewer, []int64{id})
				if err != nil || len(got) != 1 || got[id] == nil || *got[id] != f.want[id] {
					t.Fatalf("single target %d mismatch: %v", id, err)
				}
			}
		})
	}
}

func BenchmarkMutualFriendsVolume(b *testing.B) {
	for _, tc := range []struct{ contacts, perTarget, targets int }{{10, 4, 50}, {5000, 0, 50}, {5000, 120, 50}, {5000, 1000, 50}, {5000, 5000, 5}} {
		b.Run(fmt.Sprintf("%d_%d", tc.contacts, tc.perTarget), func(b *testing.B) {
			f := newMutualVolumeFixtureForTargets(b, tc.contacts, tc.perTarget, tc.targets)
			for _, n := range []int{1, len(f.page)} {
				b.Run(fmt.Sprintf("page=%d", n), func(b *testing.B) {
					for range 6 {
						if _, err := database.MutualFriendsCounts(context.Background(), f.db, f.viewer, f.page[:n]); err != nil {
							b.Fatal(err)
						}
					}
					lat := make([]int64, b.N)
					b.ReportAllocs()
					b.ResetTimer()
					for i := range lat {
						ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
						start := time.Now()
						_, err := database.MutualFriendsCounts(ctx, f.db, f.viewer, f.page[:n])
						lat[i] = time.Since(start).Nanoseconds()
						cancel()
						if err != nil {
							b.Fatal(err)
						}
					}
					b.StopTimer()
					slices.Sort(lat)
					for _, q := range []int{50, 95, 99} {
						b.ReportMetric(float64(lat[(q*b.N+99)/100-1]), fmt.Sprintf("p%d-ns", q))
					}
				})
			}
		})
	}
}
