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
	"strings"
	"testing"
	"time"

	"chatnet/internal/database"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

type nameRow string

func (r nameRow) Scan(dest ...any) error {
	if len(dest) != 1 {
		return errors.New("invalid scan")
	}
	p, ok := dest[0].(*string)
	if !ok {
		return errors.New("invalid destination")
	}
	*p = string(r)
	return nil
}

type nameDB string

func (d nameDB) QueryRow(context.Context, string, ...any) pgx.Row { return nameRow(d) }

func TestSampleRejectsNonTestDatabase(t *testing.T) {
	for _, v := range []string{"chatnet", "chatnet_it", "postgres", "testing", "test", "production_test_"} {
		if err := requireTestDatabase(context.Background(), nameDB(v)); err == nil {
			t.Fatalf("accepted %s", v)
		}
	}
	if err := requireTestDatabase(context.Background(), nameDB("test_d")); err != nil {
		t.Fatal(err)
	}
}
func TestSampleDataIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	password := os.Getenv("CHATNET_SAMPLE_PASSWORD")
	if password == "" {
		password = rand.Text()
	}
	if len(password) < 8 || len(password) > 72 {
		t.Fatal("sample password must be 8 to 72 bytes")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	var databaseName string
	if err = db.QueryRow(ctx, "SELECT current_database()").Scan(&databaseName); err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(databaseName, "test_") {
		t.Skip("requires a database name starting with test_")
	}
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	var unrelated, unrelatedPost int64
	name := fmt.Sprintf("unrelated_fixture_%d", time.Now().UnixNano())
	if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name,bio) VALUES($1,$2,'!',$2,'unrelated') RETURNING id", name+"@example.invalid", name).Scan(&unrelated); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", unrelated)
	if err = db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility) VALUES($1,'unrelated fixture post','private') RETURNING id", unrelated).Scan(&unrelatedPost); err != nil {
		t.Fatal(err)
	}
	run := func(action, expected string) {
		t.Helper()
		out, e := applySample(ctx, db, action, password)
		if e != nil || out != expected {
			t.Fatal(action, out, e)
		}
	}
	run("seed", "sample created")
	run("seed", "sample already present")
	tx, e := db.Begin(ctx)
	if e != nil {
		t.Fatal(e)
	}
	ids, e := findUsers(ctx, tx)
	if e != nil || len(ids) != 4 {
		tx.Rollback(ctx)
		t.Fatal(ids, e)
	}
	f, e := loadFixture(ctx, tx, ids)
	tx.Rollback(ctx)
	if e != nil {
		t.Fatal(e)
	}
	count := func(q string, want int, args ...any) {
		t.Helper()
		var n int
		if e = db.QueryRow(ctx, q, args...).Scan(&n); e != nil || n != want {
			t.Fatalf("sample count %d want %d: %v (%s)", n, want, e, q)
		}
	}
	count("SELECT count(*) FROM users WHERE bio=$1", 4, marker)
	count("SELECT count(*) FROM friend_connections WHERE user_low=ANY($1::bigint[]) AND user_high=ANY($1::bigint[])", 3, ids)
	count("SELECT count(*) FROM conversation_members WHERE conversation_id=$1", 4, f.Group)
	count("SELECT count(*) FROM group_channels WHERE conversation_id=$1", 1, f.Group)
	count("SELECT count(*) FROM group_activities WHERE conversation_id=$1 AND kind='poll'", 1, f.Group)
	count("SELECT count(*) FROM messages WHERE conversation_id=$1", 3, f.Group)
	count("SELECT count(*) FROM travel_trip_stages WHERE user_id=$1 AND trip_id=$2::uuid", 3, ids[0], tripID)
	count("SELECT count(*) FROM travel_expense_shares WHERE user_id=$1 AND trip_id=$2::uuid", 3, ids[0], tripID)
	count("SELECT count(*) FROM market_orders WHERE id=$1", 1, f.Order)
	count("SELECT count(*) FROM social_events WHERE id=$1", 1, f.Event)
	// A non-fixture user's reply must not be removed through a foreign-key cascade.
	var foreignComment int64
	if e = db.QueryRow(ctx, "INSERT INTO comments(post_id,user_id,content) VALUES($1,$2,'unrelated comment') RETURNING id", f.Post, unrelated).Scan(&foreignComment); e != nil {
		t.Fatal(e)
	}
	if _, e = applySample(ctx, db, "delete", ""); e == nil {
		t.Fatal("delete removed an unrelated reference")
	}
	count("SELECT count(*) FROM comments WHERE id=$1", 1, foreignComment)
	count("SELECT count(*) FROM messages WHERE conversation_id=$1", 3, f.Group)
	if _, e = db.Exec(ctx, "DELETE FROM comments WHERE id=$1 AND user_id=$2", foreignComment, unrelated); e != nil {
		t.Fatal(e)
	}
	// A journal entry can reference a contact without a foreign key. A
	// cross-fixture entry must prevent removal just like an unrelated FK.
	if _, e = db.Exec(ctx, "INSERT INTO contact_sync_heads(owner_id,revision) VALUES($1,2)", unrelated); e != nil {
		t.Fatal(e)
	}
	if _, e = db.Exec(ctx, "INSERT INTO contact_sync_changes(owner_id,revision,contact_id,membership) VALUES($1,1,$1,false),($1,2,$2,false)", unrelated, ids[0]); e != nil {
		t.Fatal(e)
	}
	if _, e = applySample(ctx, db, "delete", ""); e == nil || !strings.Contains(e.Error(), "contact journal") {
		t.Fatal("delete did not reject cross-fixture contact history", e)
	}
	count("SELECT count(*) FROM users WHERE bio=$1", 4, marker)
	count("SELECT count(*) FROM contact_sync_changes WHERE owner_id=$1", 2, unrelated)
	count("SELECT count(*) FROM messages WHERE conversation_id=$1", 3, f.Group)
	if _, e = db.Exec(ctx, "DELETE FROM contact_sync_changes WHERE owner_id=$1 AND revision=2 AND contact_id=$2", unrelated, ids[0]); e != nil {
		t.Fatal(e)
	}
	t.Run("real API smoke", func(t *testing.T) {
		authURL, chatURL, feedURL := os.Getenv("CHATNET_SAMPLE_AUTH_URL"), os.Getenv("CHATNET_SAMPLE_CHAT_URL"), os.Getenv("CHATNET_SAMPLE_FEED_URL")
		if authURL == "" || chatURL == "" || feedURL == "" {
			t.Skip("current isolated auth/chat/feed services required")
		}
		for _, base := range []string{authURL, chatURL, feedURL} {
			parsed, e := url.Parse(base)
			if e != nil || parsed.Scheme != "http" || parsed.Hostname() != "127.0.0.1" || parsed.User != nil || parsed.Path != "" || parsed.RawQuery != "" {
				t.Fatal("smoke endpoints must be local fixture services")
			}
		}
		client := &http.Client{Timeout: 15 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return errors.New("redirect denied") }}
		request := func(method, endpoint, token string, body []byte) []byte {
			t.Helper()
			r, e := http.NewRequestWithContext(ctx, method, endpoint, bytes.NewReader(body))
			if e != nil {
				t.Fatal(e)
			}
			r.Header.Set("Content-Type", "application/json")
			if token != "" {
				r.Header.Set("Authorization", "Bearer "+token)
			}
			resp, e := client.Do(r)
			if e != nil {
				t.Fatal(e)
			}
			defer resp.Body.Close()
			b, e := io.ReadAll(io.LimitReader(resp.Body, 2<<20))
			if e != nil {
				t.Fatal(e)
			}
			if resp.StatusCode != 200 {
				t.Fatalf("%s %s got status %d", method, r.URL.Path, resp.StatusCode)
			}
			return b
		}
		body, _ := json.Marshal(map[string]string{"email": email(1), "password": password})
		var session struct{ Token string }
		if e = json.Unmarshal(request("POST", authURL+"/api/auth/login", "", body), &session); e != nil || session.Token == "" {
			t.Fatal("sample login failed")
		}
		for _, v := range []struct{ base, path, want string }{
			{chatURL, "/api/conversations", groupName},
			{feedURL, "/api/feed/travel/me/trips", tripName},
			{feedURL, "/api/marketplace/orders", fmt.Sprint(f.Order)},
		} {
			if b := request("GET", v.base+v.path, session.Token, nil); !bytes.Contains(b, []byte(v.want)) {
				t.Fatalf("sample record absent from %s", v.path)
			}
		}
	})
	run("delete", "sample removed")
	run("delete", "sample already absent")
	count("SELECT count(*) FROM users WHERE bio=$1", 0, marker)
	count("SELECT count(*) FROM contact_sync_heads WHERE owner_id=ANY($1::bigint[])", 0, ids)
	count("SELECT count(*) FROM contact_sync_changes WHERE owner_id=ANY($1::bigint[]) OR contact_id=ANY($1::bigint[])", 0, ids)
	count("SELECT count(*) FROM contact_sync_heads WHERE owner_id=$1 AND revision=2", 1, unrelated)
	count("SELECT count(*) FROM contact_sync_changes WHERE owner_id=$1 AND revision=1 AND contact_id=$1", 1, unrelated)
	count("SELECT count(*) FROM conversations WHERE id=$1", 0, f.Group)
	count("SELECT count(*) FROM travel_trips WHERE user_id=$1 AND id=$2::uuid", 0, ids[0], tripID)
	count("SELECT count(*) FROM market_orders WHERE id=$1", 0, f.Order)
	count("SELECT count(*) FROM users WHERE id=$1 AND bio='unrelated'", 1, unrelated)
	count("SELECT count(*) FROM posts WHERE id=$1 AND content='unrelated fixture post'", 1, unrelatedPost)
}
