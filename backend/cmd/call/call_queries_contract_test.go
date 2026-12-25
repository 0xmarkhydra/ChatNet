package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestCallReadAuthorizationContractsIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	s := &server{db: db, redis: rdb}
	prefix := fmt.Sprintf("callread_%d", time.Now().UnixNano())
	var users [4]int64
	var tokens [4]string
	var rooms []int64
	defer func() {
		if _, err := db.Exec(context.Background(), `DELETE FROM conversations WHERE id=ANY($1::bigint[])`, rooms); err != nil {
			t.Error(err)
		}
		if _, err := db.Exec(context.Background(), `DELETE FROM users WHERE id=ANY($1::bigint[])`, users[:]); err != nil {
			t.Error(err)
		}
	}()
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	for i := range users {
		name := fmt.Sprintf("%s_%d", prefix, i)
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		tokens[i], err = authx.Sign("fixture-only", users[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	var direct, group int64
	if err := db.QueryRow(ctx, `INSERT INTO conversations(type,direct_key,created_by) VALUES('direct',$1,$2) RETURNING id`, fmt.Sprintf("%d:%d", users[0], users[1]), users[0]).Scan(&direct); err != nil {
		t.Fatal(err)
	}
	rooms = append(rooms, direct)
	if err := db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by) VALUES('group','call fixture',$1) RETURNING id`, users[0]).Scan(&group); err != nil {
		t.Fatal(err)
	}
	rooms = append(rooms, group)
	exec(`INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$3,'member'),($1,$4,'member'),($2,$3,'owner'),($2,$4,'member'),($2,$5,'admin')`, direct, group, users[0], users[1], users[2])
	create := func(room int64, status string, index int, joined bool) string {
		t.Helper()
		id := fmt.Sprintf("call_%032x", time.Now().UnixNano()+int64(index))
		exec(`INSERT INTO call_sessions(id,conversation_id,created_by,media_type,status,livekit_room) VALUES($1,$2,$3,'audio',$4,$1)`, id, room, users[0], status)
		exec(`INSERT INTO call_participants(call_id,user_id,role,joined_at) VALUES($1,$2,'host',NOW()),($1,$3,'participant',CASE WHEN $4 THEN NOW() ELSE NULL END)`, id, users[0], users[1], joined)
		return id
	}
	directCall := create(direct, "active", 0, true)
	groupCall := create(group, "ringing", 1, false)
	ended := create(group, "ended", 2, true)
	call := func(actor int, h http.HandlerFunc, path, id string, want int) []byte {
		t.Helper()
		r := httptest.NewRequest(http.MethodGet, path, nil).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		if id != "" {
			r.SetPathValue("id", id)
		}
		w := httptest.NewRecorder()
		authx.Middleware("fixture-only", h).ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("actor=%d status=%d want=%d body=%s", actor, w.Code, want, w.Body.String())
		}
		return w.Body.Bytes()
	}
	current := func(actor int) map[string]callView {
		t.Helper()
		raw := call(actor, s.currentCalls, "/api/calls/current", "", 200)
		if strings.Contains(string(raw), "livekit_room") || strings.Contains(string(raw), "roomName") {
			t.Fatal("room disclosed")
		}
		var got []callView
		if err := json.Unmarshal(raw, &got); err != nil {
			t.Fatal(err)
		}
		out := map[string]callView{}
		for _, v := range got {
			out[v.ID] = v
		}
		return out
	}
	got := current(1)
	d, g := got[directCall], got[groupCall]
	if len(got) != 2 || !d.Joined || d.Incoming || !d.CanEnd || g.Joined || !g.Incoming || g.CanEnd || g.Configured || d.Configured || got[ended].ID != "" {
		t.Fatalf("current projection %+v", got)
	}
	if got := current(0); len(got) != 2 || !got[groupCall].CanEnd || !got[groupCall].Joined {
		t.Fatal("owner control missing")
	}
	if len(current(2)) != 0 || len(current(3)) != 0 {
		t.Fatal("uninvited or outsider received current call")
	}
	for _, actor := range []int{0, 1, 2} {
		raw := call(actor, s.getCall, "/api/calls/fixture", groupCall, 200)
		if strings.Contains(string(raw), "livekit_room") || strings.Contains(string(raw), "roomName") {
			t.Fatal("internal room disclosed")
		}
		var members []participant
		if err := json.Unmarshal(call(actor, s.listParticipants, "/api/calls/fixture/participants", groupCall, 200), &members); err != nil || len(members) != 2 || members[0].UserID != users[0] || members[1].UserID != users[1] {
			t.Fatal("group participant projection changed")
		}
	}
	call(3, s.getCall, "/api/calls/fixture", groupCall, 404)
	call(3, s.listParticipants, "/api/calls/fixture/participants", groupCall, 403)
	call(1, s.getCall, "/api/calls/fixture", "invalid-call", 404)
	exec(`UPDATE call_participants SET declined_at=NOW() WHERE call_id=$1 AND user_id=$2`, groupCall, users[1])
	if got := current(1); len(got) != 1 || got[directCall].ID == "" {
		t.Fatal("declined call still current")
	}
	exec(`UPDATE call_participants SET declined_at=NULL WHERE call_id=$1 AND user_id=$2`, groupCall, users[1])
	for _, pair := range [][2]int64{{users[0], users[1]}, {users[1], users[0]}} {
		exec(`INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)`, pair[0], pair[1])
		if got := current(1); len(got) != 1 || got[groupCall].ID == "" {
			t.Fatal("blocked direct call still visible or unrelated group hidden")
		}
		call(1, s.getCall, "/api/calls/fixture", directCall, 404)
		call(1, s.listParticipants, "/api/calls/fixture/participants", directCall, 403)
		exec(`DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2`, pair[0], pair[1])
	}
	exec(`DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2`, group, users[1])
	if got := current(1); len(got) != 1 || got[groupCall].ID != "" {
		t.Fatal("removed group member still sees call")
	}
	call(1, s.getCall, "/api/calls/fixture", groupCall, 404)
	call(1, s.listParticipants, "/api/calls/fixture/participants", groupCall, 403)
}
