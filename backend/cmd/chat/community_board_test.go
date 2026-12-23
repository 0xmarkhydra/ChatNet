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
)

func TestCommunityBoardIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("set CHATNET_TEST_DATABASE_URL to run PostgreSQL board discovery test")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	secret := "board-integration-secret"
	ids := make([]int64, 2)
	tokens := make([]string, 2)
	for i := range ids {
		username := fmt.Sprintf("board_%d_%d", time.Now().UnixNano(), i)
		if err := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", username+"@example.invalid", username).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign(secret, ids[i], username, username)
		if err != nil {
			t.Fatal(err)
		}
	}
	s := &server{db: db}
	mux := http.NewServeMux()
	mux.Handle("GET /api/groups/public", authx.Middleware(secret, http.HandlerFunc(s.listPublicCommunities)))
	mux.Handle("GET /api/groups/joined", authx.Middleware(secret, http.HandlerFunc(s.listJoinedCommunities)))
	mux.Handle("GET /api/conversations/{id}/community", authx.Middleware(secret, http.HandlerFunc(s.getCommunityProfile)))
	mux.Handle("POST /api/groups/{id}/join", authx.Middleware(secret, http.HandlerFunc(s.joinPublicCommunity)))
	request := func(actor int, method, path, body string, want int) []byte {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body))
		req.Header.Set("Authorization", "Bearer "+tokens[actor])
		res := httptest.NewRecorder()
		mux.ServeHTTP(res, req)
		if res.Code != want {
			t.Fatalf("%s %s: got %d want %d: %s", method, path, res.Code, want, res.Body.String())
		}
		return res.Body.Bytes()
	}
	name := fmt.Sprintf("chatboard%d", ids[0])
	var id int64
	if err := db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by,group_rules,group_visibility)
		VALUES('group',$2,$1,'members only','public') RETURNING id`, ids[0], name).Scan(&id); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(ctx, "DELETE FROM conversations WHERE id=$1", id)
	if _, err := db.Exec(ctx, "INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner')", id, ids[0]); err != nil {
		t.Fatal(err)
	}
	path := fmt.Sprintf("/api/conversations/%d/community", id)
	request(1, "GET", path, "", 404)
	preview := path + "?preview=1"
	read := func(actor int) communityProfile {
		var v communityProfile
		if err := json.Unmarshal(request(actor, "GET", preview, "", 200), &v); err != nil {
			t.Fatal(err)
		}
		return v
	}
	if guest := read(1); guest.Role != "" || guest.CanEdit || guest.Rules != "" || guest.Pending {
		t.Fatalf("guest: %+v", guest)
	}
	if owner := read(0); owner.Role != "owner" || !owner.CanEdit || owner.Rules != "members only" {
		t.Fatalf("owner: %+v", owner)
	}
	if _, err := db.Exec(ctx, "INSERT INTO group_settings(conversation_id,require_approval) VALUES($1,true) ON CONFLICT(conversation_id) DO UPDATE SET require_approval=true", id); err != nil {
		t.Fatal(err)
	}
	request(1, "POST", fmt.Sprintf("/api/groups/%d/join", id), "", 200)
	if guest := read(1); !guest.Pending || guest.Role != "" {
		t.Fatalf("pending: %+v", guest)
	}
	list := func(actor int, scope string) []communityProfile {
		var rows []communityProfile
		if err := json.Unmarshal(request(actor, "GET", "/api/groups/"+scope+"?q="+name, "", 200), &rows); err != nil {
			t.Fatal(err)
		}
		return rows
	}
	if len(list(1, "public")) != 1 || len(list(1, "joined")) != 0 {
		t.Fatal("pending is not membership")
	}
	if _, err := db.Exec(ctx, "UPDATE conversations SET group_visibility='private' WHERE id=$1", id); err != nil {
		t.Fatal(err)
	}
	request(1, "GET", preview, "", 404)
	if len(list(0, "joined")) != 1 || len(list(1, "public")) != 0 {
		t.Fatal("private directory scope")
	}
	request(0, "GET", "/api/groups/joined?before=-1", "", 400)
}
