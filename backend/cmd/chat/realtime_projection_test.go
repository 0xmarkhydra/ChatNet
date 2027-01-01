package main

import (
	"context"
	"encoding/json"
	"net/url"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestRealtimeMessageProjectionQueryBudget(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("disposable PostgreSQL required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil || cfg.ConnConfig.Host != "127.0.0.1" || !strings.HasPrefix(cfg.ConnConfig.Database, "test_") {
		t.Fatal("requires loopback disposable PostgreSQL")
	}
	trace := &conversationQueryTrace{}
	db := newChatVolumeFixturePool(t, trace)
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	t.Setenv("MEDIA_PUBLIC_ORIGIN", "http://127.0.0.1:1")
	s := &server{db: db, jwtSecret: "fixture-only-test-key"}
	var users [2]int64
	for i, name := range []string{"projection_sender", "projection_viewer"} {
		if err := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
	}
	var room, msg int64
	if err := db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','fixture',$1) RETURNING id", users[0]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	if _, err := db.Exec(ctx, "INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner'),($1,$3,'member')", room, users[0], users[1]); err != nil {
		t.Fatal(err)
	}
	if err := db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'current fixture') RETURNING id", room, users[0]).Scan(&msg); err != nil {
		t.Fatal(err)
	}
	if _, err := db.Exec(ctx, "INSERT INTO message_attachments(message_id,storage_ref,original_name,content_type,size_bytes,kind) VALUES($1,'fixture-only','fixture.pdf','application/pdf',7,'file')", msg); err != nil {
		t.Fatal(err)
	}
	if _, err := db.Exec(ctx, "INSERT INTO message_reactions(message_id,user_id,emoji) VALUES($1,$2,'fixture')", msg, users[1]); err != nil {
		t.Fatal(err)
	}
	claims := &authx.Claims{UserID: users[1]}
	stableProjection := func(t *testing.T, m *message) string {
		t.Helper()
		if len(m.Attachments) != 1 || len(m.Reactions) != 1 || !m.Reactions[0].Mine || m.Reactions[0].Count != 1 {
			t.Fatal("incomplete message projection")
		}
		attachment := &m.Attachments[0]
		u, err := url.Parse(attachment.URL)
		if err != nil || u.Host != "127.0.0.1:1" {
			t.Fatal("unexpected fixture attachment URL")
		}
		viewer, ok := s.verifyMediaTicket(attachment.ID, u.Query())
		if !ok || viewer != claims.UserID {
			t.Fatal("fixture ticket is not scoped to viewer")
		}
		// Ticket expiry and signature are clock-dependent; compare stable fields.
		attachment.URL = u.Path
		data, err := json.Marshal(m)
		if err != nil {
			t.Fatal(err)
		}
		return string(data)
	}
	expected, err := s.loadMessage(ctx, msg, claims.UserID)
	if err != nil {
		t.Fatal(err)
	}
	// Legacy payload may be stale or omit hydration; final output must be current.
	legacy := expected
	legacy.Text = "stale fixture"
	legacy.Attachments = nil
	legacy.Reactions = nil
	want := stableProjection(t, &expected)
	for _, tc := range []struct {
		name  string
		event realtimeEvent
	}{
		{"marker", realtimeEvent{Type: "message", ConversationID: room, MessageID: msg}},
		{"updated", realtimeEvent{Type: "message.updated", ConversationID: room, MessageID: msg}},
		{"legacy", realtimeEvent{Type: "message", ConversationID: room, Message: &legacy}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			payload, err := json.Marshal(tc.event)
			if err != nil {
				t.Fatal(err)
			}
			trace.queries.Store(0)
			rendered, visible, err := s.renderRealtimeChecked(ctx, string(payload), claims)
			queries := trace.queries.Load()
			var result realtimeEvent
			if err != nil || !visible || json.Unmarshal([]byte(rendered), &result) != nil || result.Message == nil {
				t.Fatal("message projection failed")
			}
			if stableProjection(t, result.Message) != want {
				t.Fatal("rendered message differs from current projection")
			}
			if queries == 0 || queries > 8 {
				t.Fatalf("message projection used %d queries, budget 8", queries)
			}
		})
	}
}
