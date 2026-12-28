package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestPlacePostsScopePageIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	prefix := "pp_" + uuid.NewString()[:8]
	province, first, second, special := prefix, prefix+"a", prefix+"b", "vn-"+prefix
	// The exact vn- tag is intentionally in another province. The legacy
	// province endpoint includes it as well as all tags of the requested province.
	for _, tag := range []struct{ id, region string }{{first, province}, {second, province}, {special, "01"}, {prefix + "empty", province + "empty"}} {
		exec("INSERT INTO places(id,name,kind,province_code,latitude,longitude,source) VALUES($1,$1,'poi',$2,21,105,'test')", tag.id, tag.region)
		defer db.Exec(context.Background(), "DELETE FROM places WHERE id=$1", tag.id)
	}
	var users [4]int64
	var tokens [4]string
	const secret = "place-post-scope-test"
	for i := range users {
		name := fmt.Sprintf("%s_%d", prefix, i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", users[i])
		tokens[i], err = authx.Sign(secret, users[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2),($3,$1)", users[0], users[2], users[3])
	add := func(actor int, place, visibility, category string) int64 {
		t.Helper()
		var id int64
		if err := db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility,place_id,publish_location) VALUES($1,'fixture',$2,NULLIF($3,''),'{\"latitude\":21,\"longitude\":105}'::jsonb) RETURNING id", users[actor], visibility, place).Scan(&id); err != nil {
			t.Fatal(err)
		}
		if category != "" {
			exec("UPDATE posts SET topic_names=ARRAY[$2::text],topic_keys=ARRAY[$2::text] WHERE id=$1", id, category)
		}
		return id
	}
	type row struct {
		id   int64
		tag  string
		food bool
	}
	var visible []row
	for i := 0; i < 45; i++ {
		tag := []string{first, second, special}[i%3]
		topic := ""
		if i%2 == 0 {
			topic = "ẩm thực"
		}
		visible = append(visible, row{add(1, tag, "public", topic), tag, topic != ""})
	}
	// Newer excluded suffix exceeds a page. No early LIMIT may discard
	// authorized posts just because newer rows are hidden.
	for i := 0; i < 20; i++ {
		add(2, first, "public", "ẩm thực")
		add(3, first, "public", "ẩm thực")
	}
	add(1, first, "private", "ẩm thực")
	add(1, first, "friends", "ẩm thực")
	archived := add(1, first, "public", "ẩm thực")
	exec("UPDATE posts SET archived_at=now() WHERE id=$1", archived)
	removed := add(1, first, "public", "ẩm thực")
	exec("UPDATE posts SET moderation_removed_at=now() WHERE id=$1", removed)
	reported := add(1, first, "public", "ẩm thực")
	exec("INSERT INTO feed_reports(reporter_id,target_type,target_id,reason,status) VALUES($1,'post',$2,'fixture','pending')", users[0], reported)
	add(1, first, "public", "homestay")
	exec("INSERT INTO topic_preferences(user_id,topic_key,preference) VALUES($1,'homestay','mute')", users[0])
	privateOriginal := add(1, "", "private", "")
	repost := add(1, first, "public", "ẩm thực")
	exec("UPDATE posts SET repost_of=$2,repost_kind='quote' WHERE id=$1", repost, privateOriginal)
	allowedRepost := add(1, first, "public", "ẩm thực")
	exec("UPDATE posts SET repost_of=$2,repost_kind='quote' WHERE id=$1", allowedRepost, visible[0].id)
	visible = append(visible, row{allowedRepost, first, true})
	var group int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','fixture',$1) RETURNING id", users[1]).Scan(&group); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", group)
	exec("INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2),($1,$3)", group, users[0], users[1])
	community := add(1, first, "public", "ẩm thực")
	exec("UPDATE posts SET community_id=$2 WHERE id=$1", community, group)
	s := &server{db: db}
	mux := http.NewServeMux()
	mux.Handle("GET /api/feed/places/{place}/posts", authx.Middleware(secret, http.HandlerFunc(s.placePosts)))
	read := func(path string, code int) []byte {
		t.Helper()
		r := httptest.NewRequest("GET", "/api/feed/places/"+path, nil).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[0])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != code || w.Header().Get("Cache-Control") != "private, no-store" {
			t.Fatalf("%s: %d %s", path, w.Code, w.Body.String())
		}
		return w.Body.Bytes()
	}
	for _, tc := range []struct{ name, tag, kind string }{
		{"first/all", first, ""},
		{"first/food", first, "food"},
		{"first/stay", first, "stay"},
		{"second/all", second, ""},
		{"province/all", special, ""},
		{"province/food", special, "food"},
		{"empty_tag/all", prefix + "empty", ""},
		{"empty_province/all", "vn-" + province + "empty", ""},
		{"unknown_tag/all", prefix + "unknown", ""},
	} {
		t.Run(tc.name, func(t *testing.T) {
			want := []int64{}
			for i := len(visible) - 1; i >= 0; i-- {
				v := visible[i]
				if tc.tag != special && tc.tag != v.tag {
					continue
				}
				if tc.kind == "stay" || tc.kind == "food" && !v.food {
					continue
				}
				want = append(want, v.id)
			}
			var got []int64
			next := ""
			for page := 0; page < 5; page++ {
				raw := read(tc.tag+"/posts?kind="+tc.kind+next, 200)
				if strings.Contains(string(raw), "latitude") || strings.Contains(string(raw), "publishLocation") {
					t.Fatal("location leaked")
				}
				var result struct {
					Items   []placePost
					HasMore bool
				}
				if err := json.Unmarshal(raw, &result); err != nil {
					t.Fatal(err)
				}
				for _, post := range result.Items {
					got = append(got, post.ID)
				}
				if result.HasMore != (len(got) < len(want)) {
					t.Fatalf("hasMore=%v, got %d want %d", result.HasMore, len(got), len(want))
				}
				if !result.HasMore {
					break
				}
				if len(result.Items) != 15 {
					t.Fatal("bad page size")
				}
				next = fmt.Sprintf("&before=%d", result.Items[14].ID)
			}
			if !slices.Equal(got, want) {
				t.Fatalf("got=%v want=%v", got, want)
			}
		})
	}
	for _, path := range []string{first + "/posts?kind=other", first + "/posts?before=0", first + "/posts?before=-1", first + "/posts?before=9223372036854775808", first + "/posts?before=", strings.Repeat("x", 49) + "/posts"} {
		read(path, 400)
	}
	read(first+"/posts?before=9223372036854775807", 200)
	// A capped block array cannot silently omit entries when the cap is
	// exceeded. Compare the same authorized page across both query paths.
	original := read(first+"/posts", 200)
	rows, err := db.Query(ctx, `INSERT INTO users(email,username,password_hash,display_name)
 SELECT $1||i||'@example.invalid',$1||i,'!','fixture' FROM generate_series(1,127)i RETURNING id`, prefix+"_block")
	if err != nil {
		t.Fatal(err)
	}
	var extra []int64
	for rows.Next() {
		var id int64
		if err = rows.Scan(&id); err != nil {
			rows.Close()
			t.Fatal(err)
		}
		extra = append(extra, id)
	}
	err = rows.Err()
	rows.Close()
	if err != nil || len(extra) != 127 {
		t.Fatalf("block fixture count %d: %v", len(extra), err)
	}
	defer db.Exec(context.Background(), "DELETE FROM users WHERE id=ANY($1)", extra)
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) SELECT $1,id FROM unnest($2::bigint[]) AS id", users[0], extra[:126])
	if actual := read(first+"/posts", 200); !bytes.Equal(actual, original) {
		t.Fatal("128 edges changed authorized page")
	}
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", extra[126], users[0])
	if actual := read(first+"/posts", 200); !bytes.Equal(actual, original) {
		t.Fatal("129 edges changed authorized page")
	}

}
