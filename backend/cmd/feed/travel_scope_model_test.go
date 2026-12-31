package main

import (
	"context"
	"fmt"
	"net/http/httptest"
	"os"
	"reflect"
	"testing"
	"time"

	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestCollectionScopeInputMatrix(t *testing.T) {
	no, yes := false, true
	negative, zero, positive := int64(-1), int64(0), int64(42)
	type modeCase struct {
		name  string
		input *string
		// Allowed shared flags (omitted, false, true), and group IDs
		// (omitted, negative, zero, positive), as specified by the API.
		flags, groups string
		scope         *string
		legacy        bool
	}
	modes := []modeCase{{"legacy", nil, "012", "0", nil, true}}
	for _, m := range []struct{ input, flags, groups, scope string }{
		{"public", "02", "0", ""}, {"private", "01", "0", "private"},
		{"friends", "01", "0", "friends"}, {"group", "01", "3", "group"},
		{"  friends\t", "01", "0", "friends"}, {"", "", "", ""},
		{"unknown", "", "", ""}, {"PUBLIC", "", "", ""},
	} {
		var scope *string
		if m.scope != "" {
			scope = &m.scope
		}
		modes = append(modes, modeCase{m.input, &m.input, m.flags, m.groups, scope, false})
	}
	for _, mode := range modes {
		for f, flag := range []*bool{nil, &no, &yes} {
			for g, group := range []*int64{nil, &negative, &zero, &positive} {
				t.Run(fmt.Sprintf("%s/flag%d/group%d", mode.name, f, g), func(t *testing.T) {
					wantOK := false
					for _, af := range mode.flags {
						for _, ag := range mode.groups {
							wantOK = wantOK || (int(af-'0') == f && int(ag-'0') == g)
						}
					}
					shared, scope, actualGroup, legacy, ok := normalizeCollectionScope(collectionWriteInput{Shared: flag, Visibility: mode.input, GroupID: group})
					if ok != wantOK || legacy != mode.legacy {
						t.Fatalf("valid/legacy = %v/%v want %v/%v", ok, legacy, wantOK, mode.legacy)
					}
					if !ok {
						if shared || scope != nil || actualGroup != nil {
							t.Fatal("rejected input returned a visibility")
						}
						return
					}
					wantShared := mode.name == "public" || (mode.legacy && f == 2)
					if shared != wantShared || !reflect.DeepEqual(scope, mode.scope) || !reflect.DeepEqual(actualGroup, group) {
						t.Fatalf("unexpected normalized state: shared=%v scope=%v group=%v", shared, scope, actualGroup)
					}
				})
			}
		}
	}
}

// Each transition starts from a fresh persisted state and checks both the
// returned projection and committed row. Rejected transitions must not edit it.
func TestCollectionScopeTransitionIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	exec := func(query string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, query, args...); err != nil {
			t.Fatal(err)
		}
	}
	var owner, other, group, foreignGroup int64
	name := "scope_model_" + uuid.NewString()[:12]
	for i, id := range []*int64{&owner, &other} {
		n := fmt.Sprintf("%s_%d", name, i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", n+"@example.invalid", n).Scan(id); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", *id)
	}
	for _, g := range []struct {
		id      *int64
		creator int64
	}{{&group, owner}, {&foreignGroup, other}} {
		if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','scope fixture',$1) RETURNING id", g.creator).Scan(g.id); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", *g.id)
		exec("INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2)", *g.id, g.creator)
	}
	s := &server{db: db}
	no, yes := false, true
	private, friends, groupMode, public, invalid := "private", "friends", "group", "public", "unknown"
	type state struct {
		shared bool
		scope  *string
		group  *int64
	}
	publicState := state{shared: true}
	legacyPrivate := state{}
	privateState := state{scope: &private}
	friendsState := state{scope: &friends}
	groupState := state{scope: &groupMode, group: &group}
	orphanState := state{scope: &groupMode}
	initial := []struct {
		name  string
		value state
	}{
		{"public", publicState}, {"legacy-private", legacyPrivate}, {"private", privateState},
		{"friends", friendsState}, {"group", groupState}, {"orphaned-group", orphanState},
	}
	edits := []struct {
		name               string
		input              collectionWriteInput
		want               state
		preserveRestricted bool
		status             int
	}{
		{"legacy-omitted", collectionWriteInput{}, legacyPrivate, true, 200},
		{"legacy-false", collectionWriteInput{Shared: &no}, legacyPrivate, true, 200},
		{"legacy-true", collectionWriteInput{Shared: &yes}, publicState, false, 200},
		{"public", collectionWriteInput{Visibility: &public}, publicState, false, 200},
		{"private", collectionWriteInput{Visibility: &private}, privateState, false, 200},
		{"friends", collectionWriteInput{Visibility: &friends}, friendsState, false, 200},
		{"group", collectionWriteInput{Visibility: &groupMode, GroupID: &group}, groupState, false, 200},
		{"nonmember", collectionWriteInput{Visibility: &groupMode, GroupID: &foreignGroup}, state{}, false, 404},
		{"missing-group", collectionWriteInput{Visibility: &groupMode}, state{}, false, 400},
		{"contradiction", collectionWriteInput{Visibility: &friends, Shared: &yes}, state{}, false, 400},
		{"unknown", collectionWriteInput{Visibility: &invalid}, state{}, false, 400},
	}
	for _, start := range initial {
		for _, edit := range edits {
			t.Run(start.name+"/"+edit.name, func(t *testing.T) {
				id := uuid.NewString()
				exec("INSERT INTO travel_collections(user_id,id,title,shared,visibility_scope,shared_group_id) VALUES($1,$2,'original',$3,$4,$5)", owner, id, start.value.shared, start.value.scope, start.value.group)
				exec("INSERT INTO travel_collections(user_id,id,title) VALUES($1,$2,'other owner')", other, id)
				tx, err := db.Begin(ctx)
				if err != nil {
					t.Fatal(err)
				}
				defer tx.Rollback(ctx)
				input := edit.input
				input.Title = "edited"
				w := httptest.NewRecorder()
				projected, ok := s.writeTravelCollectionScope(ctx, tx, w, owner, id, input)
				want, wantTitle := start.value, "original"
				if edit.status == 200 {
					if !ok {
						t.Fatalf("write failed: %d %s", w.Code, w.Body.String())
					}
					want, wantTitle = edit.want, "edited"
					if edit.preserveRestricted && start.value.scope != nil {
						want = start.value
					}
					mode := "private"
					if want.scope != nil {
						mode = *want.scope
					} else if want.shared {
						mode = "public"
					}
					if projected.ID != id || projected.OwnerID != owner || projected.Title != wantTitle || projected.Shared != want.shared || projected.Visibility != mode || !reflect.DeepEqual(projected.GroupID, want.group) {
						t.Fatalf("unexpected projection %+v", projected)
					}
					if err = tx.Commit(ctx); err != nil {
						t.Fatal(err)
					}
				} else {
					if ok || w.Code != edit.status {
						t.Fatalf("rejected transition: got %v/%d want %d", ok, w.Code, edit.status)
					}
					if err = tx.Rollback(ctx); err != nil {
						t.Fatal(err)
					}
				}
				var got state
				var title, otherTitle string
				if err = db.QueryRow(ctx, "SELECT title,shared,visibility_scope,shared_group_id FROM travel_collections WHERE user_id=$1 AND id=$2", owner, id).Scan(&title, &got.shared, &got.scope, &got.group); err != nil {
					t.Fatal(err)
				}
				if title != wantTitle || !reflect.DeepEqual(got, want) {
					t.Fatalf("persisted state mismatch, title=%s state=%+v", title, got)
				}
				if err = db.QueryRow(ctx, "SELECT title FROM travel_collections WHERE user_id=$1 AND id=$2", other, id).Scan(&otherTitle); err != nil || otherTitle != "other owner" {
					t.Fatalf("cross-owner UUID modified: %q %v", otherTitle, err)
				}
			})
		}
	}
}
