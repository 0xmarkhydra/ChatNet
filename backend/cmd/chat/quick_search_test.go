package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestQuickChatSearchQueryLimit(t *testing.T) {
	req := httptest.NewRequest("GET", "/api/chat/search?q="+url.QueryEscape(strings.Repeat("ệ", 121)), nil)
	rec := httptest.NewRecorder()
	(&server{}).quickChatSearch(rec, req)
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("got %d, want 400", rec.Code)
	}
}

func TestQuickChatSearchIntegration(t *testing.T) {
	uri := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if uri == "" {
		t.Skip("requires disposable CHATNET_TEST_DATABASE_URL schema")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 40*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, uri)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	s := &server{db: db}
	prefix := fmt.Sprintf("quick_search_%d", time.Now().UnixNano())
	ids := make([]int64, 3)
	for i := range ids {
		if err = db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'test',$3) RETURNING id`,
			fmt.Sprintf("%s_%d@example.invalid", prefix, i), fmt.Sprintf("%s_%d", prefix, i),
			[]string{"Viewer", "Nguyễn Văn", "Blocked Author"}[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		userID := ids[i]
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", userID)
	}
	var conversations []int64
	defer func() {
		cleanup, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		if _, err := db.Exec(cleanup, "DELETE FROM conversations WHERE id=ANY($1::bigint[])", conversations); err != nil {
			t.Error("fixture conversations cleanup", err)
		}
	}()
	makeConversation := func(typ, name string, participants ...int64) int64 {
		t.Helper()
		var id int64
		if err := db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by) VALUES($1,$2,$3) RETURNING id`,
			typ, name, ids[0]).Scan(&id); err != nil {
			t.Fatal(err)
		}
		conversations = append(conversations, id)
		for _, uid := range participants {
			if _, err := db.Exec(ctx, `INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2)`, id, uid); err != nil {
				t.Fatal(err)
			}
		}
		return id
	}
	direct := makeConversation("direct", "", ids[0], ids[1])
	group := makeConversation("group", "Kế hoạch dự án", ids[0])
	privateGroup := makeConversation("group", "Kế hoạch bí mật", ids[1])
	blockedGroup := makeConversation("group", "Other team", ids[0], ids[2])
	_ = group

	message := func(cid, sender int64, text string) int64 {
		t.Helper()
		var id int64
		if err := db.QueryRow(ctx, `INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,$3) RETURNING id`,
			cid, sender, text).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	msgID := message(direct, ids[1], "Tìm kiếm nội dung trước đây")
	message(privateGroup, ids[1], "Tìm kiếm riêng tư")
	message(blockedGroup, ids[2], "Tìm kiếm bị chặn")
	if _, err := db.Exec(ctx, `INSERT INTO message_attachments(message_id,storage_ref,original_name,content_type,size_bytes,kind)
        VALUES($1,'test-private-ref','Báo cáo tài chính.pdf','application/pdf',64,'file')`, msgID); err != nil {
		t.Fatal(err)
	}
	if _, err := db.Exec(ctx, `INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)`, ids[0], ids[2]); err != nil {
		t.Fatal(err)
	}

	token, err := authx.Sign("test", ids[0], prefix, prefix)
	if err != nil {
		t.Fatal(err)
	}
	search := func(q string) quickResults {
		t.Helper()
		req := httptest.NewRequest("GET", "/api/chat/search?q="+url.QueryEscape(q), nil)
		req.Header.Set("Authorization", "Bearer "+token)
		rec := httptest.NewRecorder()
		authx.Middleware("test", http.HandlerFunc(s.quickChatSearch)).ServeHTTP(rec, req)
		if rec.Code != 200 {
			t.Fatalf("search %q: %d %s", q, rec.Code, rec.Body.String())
		}
		var got quickResults
		if err := json.Unmarshal(rec.Body.Bytes(), &got); err != nil {
			t.Fatal(err)
		}
		return got
	}
	if got := search("nguyen van"); len(got.Contacts) != 1 || got.Contacts[0].ID != ids[1] {
		t.Fatalf("contact accent match: %+v", got.Contacts)
	}
	if got := search("ke hoach du an"); len(got.Contacts) != 1 || got.Contacts[0].Conversation == nil || got.Contacts[0].Conversation.ID != group {
		t.Fatalf("group match/membership: %+v", got.Contacts)
	}
	if got := search("tim kiem"); len(got.Messages) != 1 || got.Messages[0].ID != msgID || got.Messages[0].Conversation.ID != direct {
		t.Fatalf("message visibility or accent match: %+v", got.Messages)
	}
	files := search("bao cao")
	if len(files.Files) != 1 || files.Files[0].FileName != "Báo cáo tài chính.pdf" || files.Files[0].ID != msgID {
		t.Fatalf("file name accent match: %+v", files.Files)
	}
	encoded, _ := json.Marshal(files)
	if strings.Contains(string(encoded), "test-private-ref") {
		t.Fatal("file storage reference leaked")
	}
	if _, err := db.Exec(ctx, `INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)`, ids[0], ids[1]); err != nil {
		t.Fatal(err)
	}
	if got := search("tim kiem"); len(got.Messages) != 0 {
		t.Fatalf("blocked direct leaked: %+v", got.Messages)
	}
	if got := search("bao cao"); len(got.Files) != 0 {
		t.Fatalf("blocked file leaked: %+v", got.Files)
	}
}

// A contact may enter through either friendship direction or a direct
// conversation, but multiple sources must not duplicate it or widen visibility.
func TestQuickChatSearchContactSourcesIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("requires disposable CHATNET_TEST_DATABASE_URL schema")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 40*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	prefix := fmt.Sprintf("quick_scope_%d_", time.Now().UnixNano())
	ids := make([]int64, 9)
	var conversations []int64
	t.Cleanup(func() {
		cleanup, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		if _, err := db.Exec(cleanup, "DELETE FROM conversations WHERE id=ANY($1::bigint[])", conversations); err != nil {
			t.Error(err)
		}
		if _, err := db.Exec(cleanup, "DELETE FROM users WHERE id=ANY($1::bigint[])", ids); err != nil {
			t.Error(err)
		}
	})
	for i := range ids {
		name := fmt.Sprintf("%s%d", prefix, i)
		if err := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!','Scoped Contact') RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
	}
	viewer := ids[3]
	friend := func(other int64, status string) {
		t.Helper()
		if _, err := db.Exec(ctx, "INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES($1,$2,$3,$4)", min(viewer, other), max(viewer, other), viewer, status); err != nil {
			t.Fatal(err)
		}
	}
	conversation := func(other int64, kind, name string) int64 {
		t.Helper()
		var id int64
		if err := db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES($1,$2,$3) RETURNING id", kind, name, viewer).Scan(&id); err != nil {
			t.Fatal(err)
		}
		conversations = append(conversations, id)
		if _, err := db.Exec(ctx, "INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2),($1,$3)", id, viewer, other); err != nil {
			t.Fatal(err)
		}
		return id
	}
	friend(ids[0], "accepted") // viewer is high
	friend(ids[4], "accepted") // viewer is low; duplicate direct source
	conversation(ids[4], "direct", "")
	conversation(ids[1], "direct", "")
	friend(ids[2], "pending")
	friend(ids[5], "accepted")
	friend(ids[6], "accepted")
	conversation(ids[5], "direct", "")
	conversation(ids[6], "direct", "")
	group := conversation(ids[7], "group", "Scoped Contact")
	// ids[8] is unrelated; both block directions take precedence over membership.
	if _, err := db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2),($3,$1)", viewer, ids[5], ids[6]); err != nil {
		t.Fatal(err)
	}
	token, err := authx.Sign("fixture-only", viewer, prefix+"3", "Scoped Contact")
	if err != nil {
		t.Fatal(err)
	}
	search := func(keyword string) quickResults {
		t.Helper()
		req := httptest.NewRequest("GET", "/api/chat/search?q="+url.QueryEscape(keyword), nil)
		req.Header.Set("Authorization", "Bearer "+token)
		rec := httptest.NewRecorder()
		authx.Middleware("fixture-only", http.HandlerFunc((&server{db: db}).quickChatSearch)).ServeHTTP(rec, req)
		var result quickResults
		if rec.Code != 200 || json.Unmarshal(rec.Body.Bytes(), &result) != nil {
			t.Fatalf("search: %d %s", rec.Code, rec.Body.String())
		}
		return result
	}
	got := search("scoped contact")
	if len(got.Contacts) != 4 {
		t.Fatalf("expected three unique contacts and one group, got %+v", got.Contacts)
	}
	for i, id := range []int64{ids[0], ids[1], ids[4]} {
		if got.Contacts[i].ID != id || got.Contacts[i].Conversation != nil {
			t.Fatalf("contact %d: %+v, want %d", i, got.Contacts[i], id)
		}
	}
	if got.Contacts[3].Conversation == nil || got.Contacts[3].Conversation.ID != group {
		t.Fatalf("group fallback: %+v", got.Contacts[3])
	}

	if _, err := db.Exec(ctx, "DELETE FROM user_blocks WHERE (blocker_id=$1 AND blocked_id=$2) OR (blocker_id=$3 AND blocked_id=$1)", viewer, ids[5], ids[6]); err != nil {
		t.Fatal(err)
	}
	if _, err := db.Exec(ctx, "UPDATE friend_connections SET status='accepted' WHERE user_low=$1 AND user_high=$2", ids[2], viewer); err != nil {
		t.Fatal(err)
	}
	assertTopContacts := func() {
		t.Helper()
		got := search("scoped contact")
		if len(got.Contacts) != quickSearchLimit {
			t.Fatalf("bounded search returned %+v", got.Contacts)
		}
		for i, id := range []int64{ids[0], ids[1], ids[2], ids[4], ids[5]} {
			if got.Contacts[i].ID != id || got.Contacts[i].Conversation != nil {
				t.Fatalf("bounded contact %d: %+v, want %d", i, got.Contacts[i], id)
			}
		}
	}
	assertTopContacts()
	// Five accepted friends plus four direct sources (some duplicates).
	// Exercise 128 and 129 raw sources and preserve ordering and the limit.
	for _, bounds := range [][2]int{{1, 119}, {120, 120}} {
		rows, err := db.Query(ctx, `WITH added AS (
			INSERT INTO users(email,username,password_hash,display_name)
			SELECT $1||'z'||g||'@example.invalid',$1||'z'||g,'!','Scoped Contact'
			FROM generate_series($2::int,$3::int) g RETURNING id
		)
		INSERT INTO friend_connections(user_low,user_high,requested_by,status)
		SELECT $4,id,$4,'accepted' FROM added RETURNING user_high`, prefix, bounds[0], bounds[1], viewer)
		if err != nil {
			t.Fatal(err)
		}
		for rows.Next() {
			var id int64
			if err := rows.Scan(&id); err != nil {
				rows.Close()
				t.Fatal(err)
			}
			ids = append(ids, id)
		}
		err = rows.Err()
		rows.Close()
		if err != nil {
			t.Fatal(err)
		}
		assertTopContacts()
	}
	if result := search("Nonexistent Keyword"); len(result.Contacts) != 0 || len(result.Messages) != 0 || len(result.Files) != 0 {
		t.Fatalf("unexpected matches: %+v", result)
	}
}
