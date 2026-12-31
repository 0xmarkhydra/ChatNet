package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/authx"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestGroupPermissionRevokedBeforeListIntegration(t *testing.T) {
	f := newInviteIntegrationFixture(t)
	for _, endpoint := range []string{"invites", "join-requests"} {
		for _, change := range []string{"role", "setting"} {
			t.Run(endpoint+"/"+change, func(t *testing.T) {
				room := f.group(t, true)
				link := f.invite(t, 0, room, 0)
				if endpoint == "join-requests" {
					f.request(t, 3, "POST", "/api/group-invites/"+link.Token+"/join", "", 200)
				}
				path := fmt.Sprintf("/api/conversations/%d/%s", room, endpoint)
				var initial []map[string]any
				if err := json.Unmarshal(f.request(t, 1, "GET", path, "", 200).Body.Bytes(), &initial); err != nil || len(initial) != 1 {
					t.Fatal("expected one visible item before revocation")
				}
				cfg := f.db.Config()
				cfg.MaxConns = 1
				cfg.MinConns = 0
				entered, release := make(chan struct{}), make(chan struct{})
				var once sync.Once
				unblock := func() { once.Do(func() { close(release) }) }
				defer unblock()
				var acquisitions atomic.Int32
				var armed atomic.Bool
				cfg.BeforeAcquire = func(ctx context.Context, _ *pgx.Conn) bool {
					acquisitions.Add(1)
					if armed.Load() {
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
				defer func() { unblock(); db.Close() }()
				s := &server{db: db, redis: f.rdb}
				mux := http.NewServeMux()
				mux.Handle("GET /api/conversations/{id}/invites", authx.Middleware("synthetic-group-invite-test", http.HandlerFunc(s.listGroupInvites)))
				mux.Handle("GET /api/conversations/{id}/join-requests", authx.Middleware("synthetic-group-invite-test", http.HandlerFunc(s.listGroupJoinRequests)))
				allowedReq := httptest.NewRequest("GET", path, nil).WithContext(f.ctx)
				allowedReq.Header.Set("Authorization", "Bearer "+f.tokens[1])
				allowedRec := httptest.NewRecorder()
				mux.ServeHTTP(allowedRec, allowedReq)
				if allowedRec.Code != 200 || acquisitions.Load() != 1 {
					t.Fatalf("authorized read must use one snapshot: code=%d acquisitions=%d", allowedRec.Code, acquisitions.Load())
				}
				var allowedItems []map[string]any
				if err := json.Unmarshal(allowedRec.Body.Bytes(), &allowedItems); err != nil || len(allowedItems) != 1 {
					t.Fatal("expected one authorized item")
				}
				armed.Store(true)

				ctx, cancel := context.WithTimeout(f.ctx, 10*time.Second)
				defer cancel()
				req := httptest.NewRequest("GET", path, nil).WithContext(ctx)
				req.Header.Set("Authorization", "Bearer "+f.tokens[1])
				result := make(chan *httptest.ResponseRecorder, 1)
				go func() { w := httptest.NewRecorder(); mux.ServeHTTP(w, req); result <- w }()
				select {
				case <-entered:
				case <-ctx.Done():
					t.Fatal("list did not reach snapshot-query barrier")
				}
				switch {
				case change == "role":
					_, err = f.db.Exec(ctx, "UPDATE conversation_members SET role='member' WHERE conversation_id=$1 AND user_id=$2", room, f.users[1])
				case endpoint == "invites":
					_, err = f.db.Exec(ctx, "UPDATE group_settings SET who_can_invite='owner',admin_can_invite=false WHERE conversation_id=$1", room)
				default:
					_, err = f.db.Exec(ctx, "UPDATE group_settings SET admin_can_approve=false WHERE conversation_id=$1", room)
				}
				if err != nil {
					t.Fatal(err)
				}
				unblock()
				select {
				case w := <-result:
					if acquisitions.Load() != 2 {
						t.Fatalf("revoked read performed extra query: %d", acquisitions.Load())
					}
					if w.Code != 403 {
						var got []map[string]any
						_ = json.Unmarshal(w.Body.Bytes(), &got)
						t.Fatalf("revoked list status=%d rows=%d", w.Code, len(got))
					}
				case <-ctx.Done():
					t.Fatal("list read timed out")
				}
			})
		}
	}
}

func TestGroupPermissionListSnapshotIntegration(t *testing.T) {
	f := newInviteIntegrationFixture(t)
	base := func(id int64) string { return fmt.Sprintf("/api/conversations/%d", id) }
	empty := f.group(t, true)
	for _, endpoint := range []string{"invites", "join-requests"} {
		for _, actor := range []int{0, 1} {
			if got := strings.TrimSpace(f.request(t, actor, "GET", base(empty)+"/"+endpoint, "", 200).Body.String()); got != "[]" {
				t.Fatalf("empty %s list must be []", endpoint)
			}
		}
		for _, actor := range []int{2, 3, 4} {
			f.request(t, actor, "GET", base(empty)+"/"+endpoint, "", 403)
		}
	}
	var direct int64
	if err := f.db.QueryRow(f.ctx, "INSERT INTO conversations(type,direct_key,created_by) VALUES('direct',$1,$2) RETURNING id", directKey(f.users[0], f.users[1]), f.users[0]).Scan(&direct); err != nil {
		t.Fatal(err)
	}
	defer f.db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", direct)
	if _, err := f.db.Exec(f.ctx, "INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner')", direct, f.users[0]); err != nil {
		t.Fatal(err)
	}
	for _, endpoint := range []string{"invites", "join-requests"} {
		f.request(t, 0, "GET", base(direct)+"/"+endpoint, "", 403)
	}
	group := f.group(t, true)
	path := base(group)
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := f.db.Exec(f.ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	// Alternate nullable and non-null fields to verify that array positions
	// remain aligned across the full ordered page.
	exec(`INSERT INTO group_invite_links(conversation_id,token_hash,created_by,expires_at,max_uses,use_count,revoked_at,created_at)
 SELECT $1,$2||i,$3,now()+i*interval '1 hour',CASE WHEN i%3=0 THEN NULL ELSE i+10 END,i%7,
 CASE WHEN i%4=0 THEN now()-i*interval '1 second' END,now()-i*interval '1 minute'
 FROM generate_series(1,55)i`, group, fmt.Sprintf("synthetic-page-%d-", group), f.users[0])
	// Real user IDs, unique synthetic names and timestamps; nonpending requests
	// must not take slots in the 100-item pending page.
	exec(`WITH ids AS (INSERT INTO users(email,username,password_hash,display_name)
 SELECT $1||i||'@example.invalid',$1||i,'!','Fixture '||i FROM generate_series(1,150)i RETURNING id)
 INSERT INTO group_join_requests(conversation_id,user_id,status,created_at)
 SELECT $2,id,CASE WHEN id%13=0 THEN 'rejected' WHEN id%17=0 THEN 'approved' ELSE 'pending' END,now()-id*interval '1 microsecond' FROM ids`,
		fmt.Sprintf("permission_page_%d_", group), group)
	defer f.db.Exec(context.Background(), "DELETE FROM users WHERE left(username,length($1))=$1", fmt.Sprintf("permission_page_%d_", group))
	var invites []groupInviteLink
	rows, err := f.db.Query(f.ctx, "SELECT id,expires_at,max_uses,use_count,revoked_at,created_at FROM group_invite_links WHERE conversation_id=$1 ORDER BY id DESC LIMIT 50", group)
	if err != nil {
		t.Fatal(err)
	}
	for rows.Next() {
		var v groupInviteLink
		if err = rows.Scan(&v.ID, &v.ExpiresAt, &v.MaxUses, &v.UseCount, &v.RevokedAt, &v.CreatedAt); err != nil {
			t.Fatal(err)
		}
		invites = append(invites, v)
	}
	rows.Close()
	if err = rows.Err(); err != nil {
		t.Fatal(err)
	}
	if len(invites) != 50 {
		t.Fatal("invite fixture wrong size")
	}
	var requests []groupJoinRequest
	rows, err = f.db.Query(f.ctx, `SELECT jr.id,jr.user_id,u.username,u.display_name,jr.created_at FROM group_join_requests jr JOIN users u ON u.id=jr.user_id
 WHERE jr.conversation_id=$1 AND jr.status='pending' ORDER BY jr.created_at ASC LIMIT 100`, group)
	if err != nil {
		t.Fatal(err)
	}
	for rows.Next() {
		var v groupJoinRequest
		if err = rows.Scan(&v.ID, &v.UserID, &v.Username, &v.DisplayName, &v.CreatedAt); err != nil {
			t.Fatal(err)
		}
		requests = append(requests, v)
	}
	rows.Close()
	if err = rows.Err(); err != nil {
		t.Fatal(err)
	}
	if len(requests) != 100 {
		t.Fatal("pending fixture wrong size")
	}
	check := func(actor int, endpoint string, want any) {
		t.Helper()
		body, err := json.Marshal(want)
		if err != nil {
			t.Fatal(err)
		}
		got := strings.TrimSpace(f.request(t, actor, "GET", path+"/"+endpoint, "", 200).Body.String())
		if got != string(body) {
			t.Fatalf("actor %d %s page order, fields or nullability changed", actor, endpoint)
		}
	}
	for _, actor := range []int{0, 1} {
		check(actor, "invites", invites)
		check(actor, "join-requests", requests)
	}
	f.request(t, 0, "PATCH", path+"/group-settings", `{"whoCanInvite":"everyone","adminCanApprove":false}`, 200)
	check(2, "invites", invites)
	f.request(t, 1, "GET", path+"/join-requests", "", 403)
	check(0, "join-requests", requests)
	f.request(t, 0, "PATCH", path+"/group-settings", `{"whoCanInvite":"owner","adminCanApprove":true}`, 200)
	for _, actor := range []int{1, 2, 3} {
		f.request(t, actor, "GET", path+"/invites", "", 403)
	}
	check(0, "invites", invites)
	check(1, "join-requests", requests)
}
