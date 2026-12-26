package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"testing"
	"time"

	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"golang.org/x/crypto/bcrypt"
)

func TestNativeSessionSynchronizationIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	authURL, chatURL, feedURL := os.Getenv("CHATNET_SAMPLE_AUTH_URL"), os.Getenv("CHATNET_SAMPLE_CHAT_URL"), os.Getenv("CHATNET_SAMPLE_FEED_URL")
	if dsn == "" || authURL == "" || chatURL == "" || feedURL == "" {
		t.Skip("requires isolated native Auth, Chat, Feed and PostgreSQL")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil || cfg.ConnConfig.Host != "127.0.0.1" || cfg.ConnConfig.Database != "test_d" {
		t.Fatal("native synchronization requires local test_d")
	}
	for _, base := range []string{authURL, chatURL, feedURL} {
		u, err := url.Parse(base)
		if err != nil || u.Scheme != "http" || u.Hostname() != "127.0.0.1" || u.Port() == "" || u.User != nil || u.Path != "" || u.RawQuery != "" || u.Fragment != "" {
			t.Fatal("native endpoints must be loopback fixture services")
		}
	}
	if authURL == chatURL || authURL == feedURL || chatURL == feedURL {
		t.Fatal("three independent native endpoints required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal("cannot open fixture database")
	}
	defer db.Close()
	var actual string
	if err := db.QueryRow(ctx, "SELECT current_database()").Scan(&actual); err != nil || actual != "test_d" {
		t.Fatal("wrong native fixture database")
	}
	type actor struct {
		id                    int64
		name, email, password string
	}
	a := make([]actor, 3)
	var ids []int64
	var conversation int64
	defer func() {
		c, stop := context.WithTimeout(context.Background(), 10*time.Second)
		defer stop()
		if conversation > 0 {
			if _, err := db.Exec(c, "DELETE FROM conversations WHERE id=$1", conversation); err != nil {
				t.Error("native fixture conversation cleanup failed")
			}
		}
		if _, err := db.Exec(c, "DELETE FROM users WHERE id=ANY($1::bigint[])", ids); err != nil {
			t.Error("native fixture account cleanup failed")
		}
	}()
	for i := range a {
		v := actor{name: fmt.Sprintf("qa_native_%d_%d", time.Now().UnixNano(), i), password: rand.Text()}
		v.email = v.name + "@example.invalid"
		hash, err := bcrypt.GenerateFromPassword([]byte(v.password), bcrypt.MinCost)
		if err != nil {
			t.Fatal("fixture credential generation failed")
		}
		if err := db.QueryRow(ctx, "INSERT INTO users(email,username,display_name,password_hash) VALUES($1,$2,$2,$3) RETURNING id", v.email, v.name, string(hash)).Scan(&v.id); err != nil {
			t.Fatal("native fixture account creation failed")
		}
		a[i] = v
		ids = append(ids, v.id)
	}
	if _, err := db.Exec(ctx, "INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')", a[0].id, a[1].id); err != nil {
		t.Fatal("native fixture friendship creation failed")
	}
	transport := &http.Transport{Proxy: nil}
	defer func() { transport.CloseIdleConnections() }()
	client := &http.Client{Transport: transport, Timeout: 10 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return errors.New("redirect denied") }}
	checks := 0
	request := func(base, method, path, access, key string, body any, want ...int) []byte {
		t.Helper()
		var b []byte
		if body != nil {
			var err error
			b, err = json.Marshal(body)
			if err != nil {
				t.Fatal("fixture request JSON invalid")
			}
		}
		r, err := http.NewRequestWithContext(ctx, method, base+path, bytes.NewReader(b))
		if err != nil {
			t.Fatal("native fixture request invalid")
		}
		r.Header.Set("Content-Type", "application/json")
		r.Header.Set("User-Agent", "ChatNet synthetic native QA")
		if access != "" {
			r.Header.Set("Authorization", "Bearer "+access)
		}
		if key != "" {
			r.Header.Set("Idempotency-Key", key)
		}
		resp, err := client.Do(r)
		if err != nil {
			t.Fatalf("native request failed: %s %s", method, path)
		}
		defer resp.Body.Close()
		raw, err := io.ReadAll(io.LimitReader(resp.Body, 2<<20))
		if err != nil {
			t.Fatal("native response read failed")
		}
		checks++
		for _, code := range want {
			if resp.StatusCode == code {
				return raw
			}
		}
		t.Fatalf("native %s %s status=%d want=%v", method, path, resp.StatusCode, want)
		return nil
	}
	decode := func(data []byte, target any) {
		t.Helper()
		if json.Unmarshal(data, target) != nil {
			t.Fatal("invalid native JSON response")
		}
	}
	type credentials struct{ Token, RefreshToken string }
	login := func(i int) credentials {
		t.Helper()
		var v credentials
		decode(request(authURL, "POST", "/api/auth/login", "", "", map[string]string{"email": a[i].email, "password": a[i].password}, 200), &v)
		if v.Token == "" || v.RefreshToken == "" {
			t.Fatal("native login credentials missing")
		}
		return v
	}
	phone, desktop, peer, outsider := login(0), login(0), login(1), login(2)
	if phone.Token == desktop.Token || phone.RefreshToken == desktop.RefreshToken {
		t.Fatal("independent native sessions share credentials")
	}
	var room struct{ ID int64 }
	decode(request(chatURL, "POST", "/api/conversations/direct", phone.Token, "", map[string]string{"username": a[1].name}, 200, 201), &room)
	if room.ID <= 0 {
		t.Fatal("native conversation ID absent")
	}
	conversation = room.ID
	roomPath := fmt.Sprintf("/api/conversations/%d", conversation)
	msgPath := roomPath + "/messages"
	clientID := "native-" + uuid.NewString()
	body := map[string]string{"clientId": clientID, "text": "Tin nhắn đồng bộ 旅"}
	type item struct {
		ID             int64
		Text, ClientID string
		Deleted        bool
	}
	var first, replay item
	decode(request(chatURL, "POST", msgPath, phone.Token, "", body, 201), &first)
	decode(request(chatURL, "POST", msgPath, desktop.Token, "", body, 200), &replay)
	if first.ID <= 0 || replay.ID != first.ID || replay.ClientID != clientID || replay.Text != body["text"] {
		t.Fatal("native second device duplicated or lost message")
	}
	request(chatURL, "POST", msgPath, desktop.Token, "", map[string]string{"clientId": clientID, "text": "changed"}, 409)
	request(chatURL, "GET", msgPath, outsider.Token, "", nil, 403)
	var history []item
	decode(request(chatURL, "GET", msgPath+"?after=0", peer.Token, "", nil, 200), &history)
	if len(history) != 1 || history[0].ID != first.ID || history[0].Text != body["text"] {
		t.Fatal("native peer catch-up mismatch")
	}
	var cursor struct{ LastReadMessageID int64 }
	decode(request(chatURL, "POST", roomPath+"/read", peer.Token, "", nil, 200), &cursor)
	if cursor.LastReadMessageID != first.ID {
		t.Fatal("native read cursor mismatch")
	}
	request(chatURL, "PATCH", fmt.Sprintf("/api/messages/%d", first.ID), desktop.Token, "", map[string]string{"text": "Edited on desktop"}, 200)
	decode(request(chatURL, "POST", msgPath, phone.Token, "", body, 200), &replay)
	if replay.ID != first.ID || replay.Text != "Edited on desktop" {
		t.Fatal("native retry after edit not bound to original request")
	}
	// All location values are synthetic; no geolocation or external request.
	point := map[string]any{"latitude": 0.125, "longitude": -145.25, "accuracy": 20, "capturedAt": time.Now().UTC()}
	publicBody := map[string]any{"content": "Native sync travel 旅", "visibility": "public", "publishLocation": point}
	privateBody := map[string]any{"content": "Native private note", "visibility": "private"}
	publicKey, privateKey := "native-"+uuid.NewString(), "native-"+uuid.NewString()
	var public, private, duplicate item
	decode(request(feedURL, "POST", "/api/posts", phone.Token, publicKey, publicBody, 201), &public)
	decode(request(feedURL, "POST", "/api/posts", desktop.Token, publicKey, publicBody, 201), &duplicate)
	if public.ID <= 0 || duplicate.ID != public.ID {
		t.Fatal("native feed receipt duplicated")
	}
	decode(request(feedURL, "POST", "/api/posts", desktop.Token, privateKey, privateBody, 201), &private)
	if private.ID <= 0 || private.ID == public.ID {
		t.Fatal("native private post missing")
	}
	postPath := func(id int64) string { return fmt.Sprintf("/api/posts/%d", id) }
	request(feedURL, "GET", postPath(public.ID), peer.Token, "", nil, 200)
	request(feedURL, "GET", postPath(private.ID), phone.Token, "", nil, 200)
	request(feedURL, "GET", postPath(private.ID), peer.Token, "", nil, 404)
	request(feedURL, "GET", postPath(private.ID), outsider.Token, "", nil, 404)
	repostBody := map[string]string{"kind": "quick"}
	request(feedURL, "POST", postPath(public.ID)+"/repost", peer.Token, "", repostBody, 201)
	request(feedURL, "POST", postPath(public.ID)+"/repost", peer.Token, "", repostBody, 200)
	request(feedURL, "POST", postPath(private.ID)+"/repost", peer.Token, "", repostBody, 404)
	storyKey := "native-" + uuid.NewString()
	storyBody := map[string]string{"text": "Synthetic travel story", "background": "teal"}
	var story item
	decode(request(feedURL, "POST", "/api/stories", phone.Token, storyKey, storyBody, 201), &story)
	decode(request(feedURL, "POST", "/api/stories", desktop.Token, storyKey, storyBody, 201), &duplicate)
	if story.ID <= 0 || duplicate.ID != story.ID {
		t.Fatal("native story receipt duplicated")
	}
	hasStory := func(access, query string, want bool) {
		t.Helper()
		var items []item
		decode(request(feedURL, "GET", "/api/stories"+query, access, "", nil, 200), &items)
		found := false
		for _, v := range items {
			if v.ID == story.ID {
				found = true
			}
		}
		if found != want {
			t.Fatal("native story visibility mismatch")
		}
	}
	hasStory(peer.Token, "?includeText=true", true)
	hasStory(peer.Token, "", false)
	request(feedURL, "PUT", "/api/stories/privacy/hidden-viewers", desktop.Token, "", map[string][]int64{"userIds": {a[1].id}}, 200)
	hasStory(peer.Token, "?includeText=true", false)
	hasStory(phone.Token, "?includeText=true", true)

	counts := func() {
		t.Helper()
		for _, q := range []struct {
			SQL  string
			args []any
			want int
		}{
			{"SELECT count(*) FROM messages WHERE conversation_id=$1 AND client_id=$2", []any{conversation, clientID}, 1},
			{"SELECT count(*) FROM posts WHERE user_id=$1 AND repost_of=$2 AND repost_kind='quick'", []any{a[1].id, public.ID}, 1},
			{"SELECT count(*) FROM posts WHERE user_id=$1 AND id=ANY($2::bigint[])", []any{a[0].id, []int64{public.ID, private.ID}}, 2},
			{"SELECT count(*) FROM stories WHERE user_id=$1 AND id=$2", []any{a[0].id, story.ID}, 1},
			{"SELECT count(*) FROM feed_create_receipts WHERE user_id=$1 AND idempotency_key=ANY($2::text[])", []any{a[0].id, []string{publicKey, privateKey, storyKey}}, 3},
		} {
			var got int
			if err := db.QueryRow(ctx, q.SQL, q.args...).Scan(&got); err != nil || got != q.want {
				t.Fatalf("native durable row count %d want %d", got, q.want)
			}
		}
	}
	counts()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal("native synchronization migration replay failed")
	}
	transport.CloseIdleConnections()
	counts()
	decode(request(chatURL, "POST", msgPath, desktop.Token, "", body, 200), &replay)
	if replay.ID != first.ID || replay.Text != "Edited on desktop" {
		t.Fatal("native migration replay lost message receipt")
	}
	decode(request(feedURL, "POST", "/api/posts", desktop.Token, publicKey, publicBody, 201), &duplicate)
	if duplicate.ID != public.ID {
		t.Fatal("native migration replay lost post receipt")
	}
	hasStory(peer.Token, "?includeText=true", false)
	// Warm both service caches, then revoke only the phone session via Auth.
	request(chatURL, "GET", msgPath, phone.Token, "", nil, 200)
	request(feedURL, "GET", postPath(private.ID), phone.Token, "", nil, 200)
	request(authURL, "POST", "/api/auth/logout", "", "", map[string]string{"refreshToken": phone.RefreshToken}, 204)
	request(authURL, "GET", "/api/auth/session/status", phone.Token, "", nil, 401)
	request(chatURL, "GET", msgPath, phone.Token, "", nil, 401)
	request(feedURL, "GET", postPath(private.ID), phone.Token, "", nil, 401)
	request(authURL, "GET", "/api/auth/session/status", desktop.Token, "", nil, 204)
	request(chatURL, "GET", msgPath, desktop.Token, "", nil, 200)
	request(feedURL, "GET", postPath(private.ID), desktop.Token, "", nil, 200)
	request(chatURL, "GET", msgPath, peer.Token, "", nil, 200)
	counts()
	t.Logf("native session synchronization: %d HTTP checks, 3 actors, 4 sessions, 1 message, 2 source posts, 1 repost, 1 story, 3 service processes", checks)
}
