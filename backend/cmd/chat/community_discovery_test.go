package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"context"
	"encoding/json"
	"fmt"
	"github.com/jackc/pgx/v5/pgxpool"
	"net/http"
	"net/http/httptest"
	"os"
	"testing"
	"time"
)

func TestCommunityDiscoveryIntegration(t *testing.T) {
	url := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if url == "" {
		t.Skip("local test database required")
	}
	ctx := context.Background()
	db, err := pgxpool.New(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	users := make([]int64, 3)
	tokens := make([]string, 3)
	for i := range users {
		name := fmt.Sprintf("discover_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!','Category Test') RETURNING id", name+"@example.invalid", name).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(ctx, "DELETE FROM users WHERE id=$1", users[i])
		tokens[i], _ = authx.Sign("test", users[i], name, "Category Test")
	}
	s := &server{db: db}

	name := fmt.Sprintf("discovery_%d", time.Now().UnixNano())
	groups := make([]int64, 4)
	for i := range groups {
		if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by,group_visibility) VALUES('group',$1,$2,'public') RETURNING id", name, users[0]).Scan(&groups[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(ctx, "DELETE FROM conversations WHERE id=$1", groups[i])
	}
	run := func(sql string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	run("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member')", groups[3], users[1])
	run("INSERT INTO group_join_requests(conversation_id,user_id,status) VALUES($1,$2,'pending')", groups[2], users[1])
	run("INSERT INTO group_settings(conversation_id,require_approval) VALUES($1,true) ON CONFLICT(conversation_id) DO UPDATE SET require_approval=true", groups[1])
	query := func(actor int, suffix string) []communityProfile {
		t.Helper()
		req := httptest.NewRequest("GET", "/api/groups/public?q="+name+suffix, nil)
		req.Header.Set("Authorization", "Bearer "+tokens[actor])
		out := httptest.NewRecorder()
		authx.Middleware("test", http.HandlerFunc(s.listPublicCommunities)).ServeHTTP(out, req)
		var items []communityProfile
		if out.Code != 200 || json.Unmarshal(out.Body.Bytes(), &items) != nil {
			t.Fatal(out.Code, out.Body.String())
		}
		return items
	}
	run("UPDATE conversations SET group_topic='Travel' WHERE id=$1", groups[0])
	if items := query(1, "&suggested=1&topic=Travel&limit=1"); len(items) != 1 || items[0].ID != groups[0] {
		t.Fatal("topic filter applied after paging")
	}
	if len(query(1, "")) != 4 || len(query(2, "&suggested=1")) != 4 {
		t.Fatal("wrong visibility scope")
	}
	if items := query(1, "&suggested=1&limit=1"); len(items) != 1 || items[0].ID != groups[1] || !items[0].Approval {
		t.Fatal("membership or approval", items)
	}
	if items := query(1, fmt.Sprintf("&suggested=1&before=%d", groups[1])); len(items) != 1 || items[0].ID != groups[0] {
		t.Fatal("cursor", items)
	}
	run("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", users[0], users[1])
	if len(query(1, "&suggested=1")) != 0 {
		t.Fatal("blocked group")
	}
}
