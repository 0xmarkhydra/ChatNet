package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/authx"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// Deterministically change the role between the initial authorization query
// and the data query; no sleeps or production sessions are required.
func TestGroupAuditRoleRevokedBeforeReadIntegration(t *testing.T) {
	f := newInviteIntegrationFixture(t)
	room := f.group(t, false)
	cfg := f.db.Config()
	cfg.MaxConns = 1
	cfg.MinConns = 0
	entered, release := make(chan struct{}), make(chan struct{})
	var once sync.Once
	unblock := func() { once.Do(func() { close(release) }) }
	defer unblock()
	var acquisitions atomic.Int32
	cfg.BeforeAcquire = func(ctx context.Context, _ *pgx.Conn) bool {
		if acquisitions.Add(1) == 2 {
			close(entered)
			select {
			case <-release:
				return true
			case <-ctx.Done():
				return false
			}
		}
		return true
	}
	db, err := pgxpool.NewWithConfig(f.ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	// Release the barrier before pool shutdown on an unsuccessful test.
	defer func() { unblock(); db.Close() }()
	s := &server{db: db, redis: f.rdb}
	mux := http.NewServeMux()
	mux.Handle("GET /api/conversations/{id}/admin-audit", authx.Middleware("synthetic-group-invite-test", http.HandlerFunc(s.listGroupAudit)))
	ctx, cancel := context.WithTimeout(f.ctx, 10*time.Second)
	defer cancel()
	req := httptest.NewRequest("GET", fmt.Sprintf("/api/conversations/%d/admin-audit", room), nil).WithContext(ctx)
	req.Header.Set("Authorization", "Bearer "+f.tokens[1])
	result := make(chan *httptest.ResponseRecorder, 1)
	go func() { w := httptest.NewRecorder(); mux.ServeHTTP(w, req); result <- w }()
	select {
	case <-entered:
	case <-ctx.Done():
		t.Fatal("audit did not reach data query barrier")
	}
	if _, err = f.db.Exec(ctx, "UPDATE conversation_members SET role='member' WHERE conversation_id=$1 AND user_id=$2", room, f.users[1]); err != nil {
		t.Fatal(err)
	}
	unblock()
	select {
	case w := <-result:
		if w.Code != 403 {
			var got []map[string]any
			_ = json.Unmarshal(w.Body.Bytes(), &got)
			t.Fatalf("revoked administrator read status=%d rows=%d", w.Code, len(got))
		}
	case <-ctx.Done():
		t.Fatal("audit read timed out")
	}
}

func TestGroupAuditPageVisibilityIntegration(t *testing.T) {
	f := newInviteIntegrationFixture(t)
	room, other := f.group(t, false), f.group(t, false)
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := f.db.Exec(f.ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	channel := func(group int64, name string, private, deleted bool) int64 {
		t.Helper()
		var id int64
		if err := f.db.QueryRow(f.ctx, `INSERT INTO group_channels(conversation_id,name,created_by,private,deleted_at)
 VALUES($1,$2,$3,$4,CASE WHEN $5::boolean THEN now() END) RETURNING id`, group, name, f.users[0], private, deleted).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	hidden := channel(room, "hidden", true, false)
	chosen := channel(room, "chosen", true, false)
	public := channel(room, "public", false, false)
	deleted := channel(room, "deleted", false, true)
	foreign := channel(other, "foreign", false, false)
	exec("INSERT INTO group_channel_members(channel_id,conversation_id,user_id) VALUES($1,$2,$3)", chosen, room, f.users[1])
	message := func(group int64, ch any) int64 {
		t.Helper()
		var id int64
		if err := f.db.QueryRow(f.ctx, "INSERT INTO messages(conversation_id,user_id,text,channel_id) VALUES($1,$2,'audit fixture',$3) RETURNING id", group, f.users[0], ch).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	hm, cm, pm, dm, fm, root := message(room, hidden), message(room, chosen), message(room, public), message(room, deleted), message(other, foreign), message(room, nil)
	type expected struct {
		id                       int64
		owner, admin, chosenOnly bool
	}
	var initial int64
	if err := f.db.QueryRow(f.ctx, "SELECT max(id) FROM group_admin_audit WHERE conversation_id=$1", room).Scan(&initial); err != nil {
		t.Fatal(err)
	}
	want := []expected{{id: initial, owner: true, admin: true}}
	insert := func(details map[string]any, owner, admin, chosenOnly bool) {
		t.Helper()
		body, err := json.Marshal(details)
		if err != nil {
			t.Fatal(err)
		}
		var id int64
		// A deleted actor must still produce a stable empty username and null ID.
		if err = f.db.QueryRow(f.ctx, "INSERT INTO group_admin_audit(conversation_id,actor_id,action,details) VALUES($1,NULL,'fixture',$2::jsonb) RETURNING id", room, body).Scan(&id); err != nil {
			t.Fatal(err)
		}
		want = append(want, expected{id, owner, admin, chosenOnly})
	}
	for i := 0; i < 8; i++ {
		for _, c := range []struct {
			details                  map[string]any
			owner, admin, chosenOnly bool
		}{
			{map[string]any{}, true, true, false},
			{map[string]any{"channelId": nil}, true, true, false},
			{map[string]any{"channelId": 0}, true, true, false},
			{map[string]any{"channelId": public}, true, true, false},
			{map[string]any{"channelId": deleted}, true, true, false},
			{map[string]any{"channelId": hidden}, true, false, false},
			{map[string]any{"channelId": chosen}, true, true, true},
			{map[string]any{"channelId": foreign}, false, false, false},
			{map[string]any{"messageId": hm}, true, false, false},
			{map[string]any{"messageId": cm}, true, true, true},
			{map[string]any{"messageId": pm}, true, true, false},
			{map[string]any{"messageId": dm}, true, true, false},
			{map[string]any{"messageId": fm}, false, false, false},
			{map[string]any{"messageId": root}, true, true, false},
			{map[string]any{"messageId": nil}, false, false, false},
			{map[string]any{"messageId": int64(9223372036854775807)}, false, false, false},
			{map[string]any{"channelId": public, "messageId": hm}, true, false, false},
			{map[string]any{"channelId": hidden, "messageId": pm}, true, false, false},
		} {
			insert(c.details, c.owner, c.admin, c.chosenOnly)
		}
	}
	// Newest 80 rows are denied to the administrator. This forces the fallback
	// rather than just checking the newest-page accelerator.
	for i := 0; i < 80; i++ {
		insert(map[string]any{"channelId": hidden}, true, false, false)
	}
	path := fmt.Sprintf("/api/conversations/%d/admin-audit", room)
	readAll := func(actor int, revoked bool) {
		t.Helper()
		var ids []int64
		for i := len(want) - 1; i >= 0; i-- {
			v := want[i]
			if actor == 0 && v.owner || actor == 1 && v.admin && !(revoked && v.chosenOnly) {
				ids = append(ids, v.id)
			}
		}
		before := int64(9223372036854775807)
		for off := 0; ; {
			w := f.request(t, actor, "GET", fmt.Sprintf("%s?before=%d", path, before), "", 200)
			var page []struct {
				ID      int64  `json:"id"`
				ActorID *int64 `json:"actorId"`
				Actor   string `json:"actor"`
				Action  string `json:"action"`
			}
			if err := json.Unmarshal(w.Body.Bytes(), &page); err != nil {
				t.Fatal(err)
			}
			n := min(50, len(ids)-off)
			if len(page) != n {
				t.Fatalf("actor %d page len=%d want=%d", actor, len(page), n)
			}
			if n == 0 {
				break
			}
			for i, v := range page {
				if v.ID != ids[off+i] {
					t.Fatalf("actor %d row=%d want=%d", actor, v.ID, ids[off+i])
				}
				if v.Action == "fixture" && (v.ActorID != nil || v.Actor != "") {
					t.Fatal("null actor serialization changed")
				}
			}
			off += n
			before = page[n-1].ID
		}
	}
	readAll(0, false)
	readAll(1, false)
	exec("DELETE FROM group_channel_members WHERE channel_id=$1 AND user_id=$2", chosen, f.users[1])
	readAll(1, true)
	for _, actor := range []int{2, 3, 4} {
		f.request(t, actor, "GET", path, "", 403)
	}
	f.request(t, 1, "GET", path+"?before=0", "", 400)
	f.request(t, 2, "GET", path+"?before=0", "", 403)
}
