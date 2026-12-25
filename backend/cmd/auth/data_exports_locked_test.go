package main

import (
	"archive/zip"
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"chatnet/internal/objectstore"
)

func TestDataExportLeavesOutLockedChatsIntegration(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, ids := dataExportFixture(t, ctx)
	exec := func(query string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, query, args...); err != nil {
			t.Fatal(err)
		}
	}
	// Each chat holds one message with one attachment from account 0. The other
	// member's lock on the open chat must not change account 0's export.
	var chats [2]int64
	for i, name := range []string{"open", "locked"} {
		if err := db.QueryRow(ctx, "INSERT INTO conversations(type) VALUES('direct') RETURNING id").Scan(&chats[i]); err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", chats[i]) })
		exec("INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2),($1,$3)", chats[i], ids[0], ids[1])
		var message int64
		if err := db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,$3) RETURNING id", chats[i], ids[0], name+"-chat-text").Scan(&message); err != nil {
			t.Fatal(err)
		}
		exec("INSERT INTO message_attachments(message_id,kind,original_name,content_type,size_bytes,storage_ref) VALUES($1,'file',$2,'application/octet-stream',10,$3)", message, name+"-chat-file", fmt.Sprintf("s3://fixture/chatnet/chat/%d/%s.bin", ids[0], name))
	}
	exec("UPDATE conversation_members SET locked_at=NOW() WHERE conversation_id=$1 AND user_id=$2", chats[0], ids[1])
	exec("UPDATE conversation_members SET locked_at=NOW() WHERE conversation_id=$1 AND user_id=$2", chats[1], ids[0])

	var opened []string
	object := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		opened = append(opened, r.URL.Path)
		w.Header().Set("Content-Length", "10")
		w.Write(make([]byte, 10))
	}))
	defer object.Close()
	for key, val := range map[string]string{"S3_ENDPOINT": object.URL, "S3_BUCKET": "fixture", "S3_REGION": "us-east-1", "S3_ACCESS_KEY_ID": "fixture", "S3_SECRET_ACCESS_KEY": "fixture", "S3_FORCE_PATH_STYLE": "true"} {
		t.Setenv(key, val)
	}
	s := &server{db: db}
	store := objectstore.NewFromEnv()
	export := func(user int64) (messages, manifest, notice string) {
		t.Helper()
		var id int64
		if err := db.QueryRow(ctx, "INSERT INTO account_data_exports(user_id) VALUES($1) RETURNING id", user).Scan(&id); err != nil {
			t.Fatal(err)
		}
		if worked, err := s.processOneDataExport(ctx, store); err != nil || !worked {
			t.Fatal(worked, err)
		}
		var raw []byte
		if err := db.QueryRow(ctx, "SELECT string_agg(content,''::bytea ORDER BY part) FROM account_data_export_chunks WHERE export_id=$1", id).Scan(&raw); err != nil {
			t.Fatal(err)
		}
		z, err := zip.NewReader(bytes.NewReader(raw), int64(len(raw)))
		if err != nil {
			t.Fatal(err)
		}
		read := func(name string) string {
			f, e := z.Open(name)
			if e != nil {
				t.Fatal(e)
			}
			defer f.Close()
			b, e := io.ReadAll(f)
			if e != nil {
				t.Fatal(e)
			}
			return string(b)
		}
		return read("messages.json"), read("files.json"), read("notice.json")
	}

	messages, manifest, notice := export(ids[0])
	if !strings.Contains(messages, "open-chat-text") || !strings.Contains(manifest, "open-chat-file") {
		t.Fatal("open chat missing", messages, manifest)
	}
	if strings.Contains(messages, "locked-chat-text") || strings.Contains(manifest, "locked-chat-file") || strings.Contains(strings.Join(opened, " "), "locked.bin") {
		t.Fatal("locked chat exported", messages, manifest, opened)
	}
	var languages map[string]string
	if err := json.Unmarshal([]byte(notice), &languages); err != nil {
		t.Fatal(err)
	}
	for _, code := range []string{"vi", "en", "zh", "ja", "ko"} {
		if languages[code] == "" {
			t.Fatal("notice missing", code)
		}
	}

	// Removing the lock brings the chat back, and the notice stays the same.
	exec("UPDATE conversation_members SET locked_at=NULL WHERE user_id=$1", ids[0])
	messages, manifest, unlockedNotice := export(ids[0])
	if !strings.Contains(messages, "locked-chat-text") || !strings.Contains(manifest, "locked-chat-file") {
		t.Fatal("unlocked chat missing", messages, manifest)
	}
	if unlockedNotice != notice {
		t.Fatal("notice reveals locked chats")
	}
}
