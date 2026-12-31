package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"reflect"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/mediax"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestVideoFeedIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, e := pgxpool.New(ctx, dsn)
	if e != nil {
		t.Fatal(e)
	}
	defer db.Close()
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	const secret = "video-feed-fixture"
	var ids [4]int64
	var names [4]string
	marker := fmt.Sprintf("vf%d", time.Now().UnixNano())
	topic := "video travel fixture " + marker
	defer func() {
		if _, err := db.Exec(context.Background(), "DELETE FROM topics WHERE key=$1", topic); err != nil {
			t.Errorf("clean fixture topic: %v", err)
		}
	}()
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		names[i] = fmt.Sprintf("%s_%d", marker, i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
	}
	for _, i := range []int{1, 3} {
		exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')", ids[0], ids[i])
	}
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[3], ids[0])
	postID := func(actor int, visibility string, topiced bool, kinds ...string) int64 {
		t.Helper()
		var id int64
		topics := []string{}
		if topiced {
			topics = []string{topic}
		}
		if e := db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility,topic_keys,topic_names) VALUES($1,$2,$3,$4,$4) RETURNING id", ids[actor], marker, visibility, topics).Scan(&id); e != nil {
			t.Fatal(e)
		}
		for i, k := range kinds {
			typ := "image/png"
			if k == "video" {
				typ = "video/mp4"
			}
			exec("INSERT INTO post_attachments(post_id,storage_ref,original_name,content_type,size_bytes,kind,position) VALUES($1,$2,$3,$4,12345,$5,$6)", id, fmt.Sprintf("fixture-%d-%d", id, i), "fixture."+k, typ, k, i)
		}
		return id
	}
	image := postID(0, "private", false, "image")
	friend := postID(1, "friends", false, "image", "video")
	publicFriend := postID(1, "public", true, "video")
	hidden := postID(2, "friends", false, "video")
	stranger := postID(2, "public", true, "video")
	blocked := postID(3, "public", true, "video")
	var repost int64
	if e = db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility,repost_kind,repost_of) VALUES($1,$2,'public','quick',$3) RETURNING id", ids[0], marker, publicFriend).Scan(&repost); e != nil {
		t.Fatal(e)
	}
	defer db.Exec(context.Background(), "DELETE FROM posts WHERE id=$1", repost)
	token, e := authx.Sign(secret, ids[0], names[0], names[0])
	if e != nil {
		t.Fatal(e)
	}
	s := &server{db: db, redis: rdb}
	mux := http.NewServeMux()
	mux.Handle("GET /api/posts", authx.Middleware(secret, http.HandlerFunc(s.list)))
	req := func(path string, status int) []post {
		t.Helper()
		r := httptest.NewRequest("GET", path, nil).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s got%d want%d %s", path, w.Code, status, w.Body.String())
		}
		if status != 200 {
			return nil
		}
		var p []post
		if json.Unmarshal(w.Body.Bytes(), &p) != nil {
			t.Fatal(w.Body.String())
		}
		return p
	}
	base := "/api/posts?q=" + url.QueryEscape(marker)
	req(base+"&media=image", 400)
	req(base+"&media=", 400)
	all := req(base+"&media=video", 200)
	want := map[int64]bool{friend: true, publicFriend: true, stranger: true, repost: true}
	if len(all) != len(want) {
		t.Fatalf("video results %+v want %v (hidden %d blocked %d image %d)", all, want, hidden, blocked, image)
	}
	orderedIDs := []int64{repost, stranger, publicFriend, friend}
	byID := make(map[int64]post, len(all))
	for i, p := range all {
		if p.ID != orderedIDs[i] {
			t.Fatalf("video order at %d: got %d want %d", i, p.ID, orderedIDs[i])
		}
		byID[p.ID] = p
		if !want[p.ID] {
			t.Fatal("unexpected", p.ID)
		}
		if p.ID == friend && (len(p.Attachments) != 2 || p.Attachments[1].Kind != "video" || p.Attachments[1].SizeBytes != 12345) {
			t.Fatal("multi attachment", p)
		}
	}
	// Compare durable fields across the existing list and page requests;
	// recommendation order is page-relative, not persisted post data.
	checkProjection := func(got, expected post) {
		t.Helper()
		if got.ID != expected.ID || got.Author != expected.Author || got.AuthorDisplayName != expected.AuthorDisplayName ||
			got.Content != expected.Content || got.Visibility != expected.Visibility || got.Saved != expected.Saved ||
			!got.CreatedAt.Equal(expected.CreatedAt) || !got.UpdatedAt.Equal(expected.UpdatedAt) ||
			got.RepostKind != expected.RepostKind || !reflect.DeepEqual(got.OriginalPost, expected.OriginalPost) ||
			!reflect.DeepEqual(got.Attachments, expected.Attachments) || !reflect.DeepEqual(got.Topics, expected.Topics) {
			t.Fatalf("video projection changed for post %d", expected.ID)
		}
	}
	legacy := req(base, 200)
	if len(legacy) != len(want)+1 {
		t.Fatal("old list must still include image")
	}
	for i, id := range orderedIDs {
		checkProjection(legacy[i], byID[id])
	}
	if legacy[len(orderedIDs)].ID != image || len(legacy[len(orderedIDs)].Attachments) != 1 ||
		legacy[len(orderedIDs)].Attachments[0].Kind != "image" {
		t.Fatal("legacy image metadata missing")
	}
	following := req(base+"&media=video&scope=following", 200)
	if len(following) != 3 {
		t.Fatal("following", following)
	}
	for _, p := range following {
		if p.ID == stranger {
			t.Fatal("unrelated in following")
		}
	}
	byTopic := req(base+"&media=video&scope=following&topic="+url.QueryEscape(topic), 200)
	if len(byTopic) != 1 || byTopic[0].ID != publicFriend {
		t.Fatal("following topic", byTopic)
	}
	seen := map[int64]bool{}
	before := int64(0)
	for i := 0; i < 4; i++ {
		path := base + "&media=video&limit=2"
		if before > 0 {
			path += fmt.Sprintf("&before=%d", before)
		}
		page := req(path, 200)
		if len(page) == 0 {
			break
		}
		if len(page) != min(2, len(orderedIDs)-len(seen)) {
			t.Fatalf("unexpected page length %d", len(page))
		}
		for _, p := range page {
			if seen[p.ID] || !want[p.ID] || p.ID != orderedIDs[len(seen)] {
				t.Fatal("page duplicated/unexpected", p.ID)
			}
			checkProjection(p, byID[p.ID])
			seen[p.ID] = true
		}
		before = page[len(page)-1].ID
	}
	if len(seen) != len(want) {
		t.Fatal("missing videos across pages", seen)
	}
	t.Run("saved_video_reposts_across_devices", func(t *testing.T) {
		second, err := authx.Sign(secret, ids[0], names[0], names[0], "video-fixture-second-device")
		if err != nil {
			t.Fatal(err)
		}
		var quote int64
		if err := db.QueryRow(ctx, `INSERT INTO posts(user_id,content,visibility,repost_kind,repost_of)
 VALUES($1,$2,'public','quote',$3) RETURNING id`, ids[0], marker+" quote", publicFriend).Scan(&quote); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM posts WHERE id=$1", quote)
		for _, id := range []int64{image, friend, publicFriend, repost, quote} {
			exec("INSERT INTO saved_posts(user_id,post_id) VALUES($1,$2)", ids[0], id)
		}
		attachments := func(id int64) []mediax.Attachment {
			t.Helper()
			rows, err := db.Query(ctx, `SELECT id,storage_ref,original_name,size_bytes,content_type,kind
 FROM post_attachments WHERE post_id=$1 ORDER BY position,id`, id)
			if err != nil {
				t.Fatal(err)
			}
			defer rows.Close()
			var result []mediax.Attachment
			for rows.Next() {
				var a mediax.Attachment
				if err := rows.Scan(&a.ID, &a.StorageRef, &a.Name, &a.SizeBytes, &a.ContentType, &a.Kind); err != nil {
					t.Fatal(err)
				}
				result = append(result, a)
			}
			if err := rows.Err(); err != nil {
				t.Fatal(err)
			}
			return result
		}
		sourceMedia, mixedMedia := attachments(publicFriend), attachments(friend)
		if len(sourceMedia) != 1 || len(mixedMedia) != 2 {
			t.Fatal("invalid fixture media")
		}
		oldToken := token
		defer func() { token = oldToken }()
		wantIDs := []int64{quote, repost, publicFriend, friend}
		for _, device := range []string{oldToken, second} {
			token = device
			path := base + "&scope=saved&media=video&limit=2"
			var got []post
			for offset := 0; offset < len(wantIDs); offset += 2 {
				page := req(path, 200)
				if len(page) != 2 {
					t.Fatalf("page %d: got %d videos", offset/2, len(page))
				}
				got = append(got, page...)
				path = base + fmt.Sprintf("&scope=saved&media=video&limit=2&before=%d", page[1].ID)
			}
			if len(req(path, 200)) != 0 {
				t.Fatal("unexpected additional saved videos")
			}
			for i, p := range got {
				if p.ID != wantIDs[i] || !p.Saved {
					t.Fatalf("saved video %d: id=%d saved=%v", i, p.ID, p.Saved)
				}
				if i < 2 {
					kind := []string{"quote", "quick"}[i]
					if p.RepostKind != kind || p.OriginalPost == nil || p.OriginalPost.ID != publicFriend ||
						p.OriginalPost.Author != names[1] || p.OriginalPost.Content != marker ||
						!reflect.DeepEqual(p.OriginalPost.Attachments, sourceMedia) || len(p.Attachments) != 0 {
						t.Fatalf("repost lost original media or metadata: %+v", p)
					}
				} else {
					expected := sourceMedia
					if p.ID == friend {
						expected = mixedMedia
					}
					if !reflect.DeepEqual(p.Attachments, expected) {
						t.Fatalf("post %d attachment metadata changed: %+v", p.ID, p.Attachments)
					}
				}
			}
			if got[0].Content != marker+" quote" || len(req(base+"&scope=saved", 200)) != 5 {
				t.Fatal("quote text or legacy saved list changed")
			}
		}
		var saved int
		if err := db.QueryRow(ctx, "SELECT count(*) FROM saved_posts WHERE user_id=$1", ids[0]).Scan(&saved); err != nil || saved != 5 {
			t.Fatalf("read changed saved rows: %d, %v", saved, err)
		}
		if !reflect.DeepEqual(attachments(publicFriend), sourceMedia) || !reflect.DeepEqual(attachments(friend), mixedMedia) {
			t.Fatal("read changed persisted media")
		}
	})
	// EXPLAIN the production SQL with a nontrivial disposable data set.
	exec(`INSERT INTO posts(user_id,content,visibility,topic_keys,topic_names)
 SELECT $1,'plan fixture','public',ARRAY[$2::text],ARRAY[$2::text] FROM generate_series(1,3000)`, ids[1], topic)
	exec(`INSERT INTO post_attachments(post_id,storage_ref,original_name,content_type,size_bytes,kind)
 SELECT id,'fixture-plan-'||id,'fixture.mp4','video/mp4',12345,'video' FROM posts WHERE user_id=$1 AND content='plan fixture' AND id%10=0`, ids[1])
	exec("ANALYZE posts")
	exec("ANALYZE post_attachments")
	rows, e := db.Query(ctx, "EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT) "+feedListSQL, 0, ids[0], 30, "following", "", "", int64(0), topic, false, time.Now(), 0, false, false, int64(0), "video")
	if e != nil {
		t.Fatal(e)
	}
	defer rows.Close()
	for rows.Next() {
		var line string
		if e = rows.Scan(&line); e != nil {
			t.Fatal(e)
		}
		t.Log("VIDEO_PLAN " + line)
	}
	if e = rows.Err(); e != nil {
		t.Fatal(e)
	}
}
