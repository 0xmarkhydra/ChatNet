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
	"chatnet/internal/mediax"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestSharedStatsIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	var ids [4]int64
	var tokens [4]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("sharedstats_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign("shared-stats-test", ids[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	var room, channel int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','stats fixture',$1) RETURNING id", ids[0]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	defer db.Exec(context.Background(), "DELETE FROM messages WHERE conversation_id=$1", room)
	for i := 0; i < 3; i++ {
		role := "member"
		if i == 0 {
			role = "owner"
		}
		exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,$3)", room, ids[i], role)
	}
	if err = db.QueryRow(ctx, "INSERT INTO group_channels(conversation_id,name,created_by) VALUES($1,'channel fixture',$2) RETURNING id", room, ids[0]).Scan(&channel); err != nil {
		t.Fatal(err)
	}
	msg := func(sender int, when, text string, ch int64) int64 {
		t.Helper()
		var id int64
		if err = db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,text,created_at,channel_id) VALUES($1,$2,$3,$4::timestamptz,NULLIF($5,0)) RETURNING id", room, ids[sender], text, when, ch).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	attach := func(id int64, kind string, bytes int) {
		t.Helper()
		exec("INSERT INTO message_attachments(message_id,storage_ref,original_name,content_type,size_bytes,kind) VALUES($1,$2,'fixture','application/octet-stream',$3,$4)", id, fmt.Sprintf("fixture-%d-%s", id, kind), bytes, kind)
	}
	old := msg(0, "2026-01-01T00:00:00Z", "old", 0)
	attach(old, "image", 999)
	exec("UPDATE conversation_members SET cleared_through_message_id=$3 WHERE conversation_id=$1 AND user_id=$2", room, ids[1], old)
	media := msg(0, "2026-01-31T18:00:00Z", "media", 0)
	attach(media, "image", 100)
	attach(media, "video", 200)
	files := msg(0, "2026-02-01T00:00:00Z", "files", 0)
	attach(files, "file", 300)
	attach(files, "audio", 400)
	msg(0, "2026-01-10T00:00:00Z", "https://example.invalid fixture", 0)
	audio := msg(0, "2026-01-31T16:00:00Z", "audio", 0)
	attach(audio, "audio", 50)
	deleted := msg(0, "2026-02-01T00:00:00Z", "deleted", 0)
	attach(deleted, "file", 999)
	exec("UPDATE messages SET deleted_at=NOW() WHERE id=$1", deleted)
	expired := msg(0, "2026-02-01T00:00:00Z", "expired", 0)
	attach(expired, "image", 999)
	exec("UPDATE messages SET expires_at=NOW()-INTERVAL '1 second' WHERE id=$1", expired)
	blocked := msg(2, "2026-02-01T00:00:00Z", "blocked", 0)
	attach(blocked, "file", 999)
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[1], ids[2])
	ch := msg(0, "2026-02-01T00:00:00Z", "channel", channel)
	attach(ch, "file", 700)
	s := &server{db: db, redis: rdb, jwtSecret: "shared-stats-test"}
	mux := http.NewServeMux()
	mux.Handle("GET /api/conversations/{id}/shared", authx.Middleware("shared-stats-test", http.HandlerFunc(s.listSharedContent)))
	mux.Handle("GET /api/conversations/{id}/shared/stats", authx.Middleware("shared-stats-test", http.HandlerFunc(s.sharedContentStats)))
	base := fmt.Sprintf("/api/conversations/%d/shared", room)
	call := func(actor int, path string, code int) []byte {
		t.Helper()
		r := httptest.NewRequest("GET", path, nil).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != code {
			t.Fatalf("%s %d want %d %s", path, w.Code, code, w.Body.String())
		}
		if code == 200 && strings.Contains(path, "/stats") && w.Header().Get("Cache-Control") != "no-store" {
			t.Fatal("shared statistics response cacheable")
		}
		return w.Body.Bytes()
	}
	get := func(path string) sharedStats {
		t.Helper()
		var x sharedStats
		if e := json.Unmarshal(call(1, path, 200), &x); e != nil {
			t.Fatal(e)
		}
		var sum sharedCount
		for _, m := range x.Months {
			var kinds sharedCount
			for _, k := range m.ByKind {
				kinds = addSharedCount(kinds, k)
			}
			if kinds != m.Total {
				t.Fatal("month kinds mismatch", m)
			}
			sum = addSharedCount(sum, m.Total)
		}
		if sum != x.Total {
			t.Fatal("months mismatch", sum, x.Total)
		}
		return x
	}
	stats := get(base + "/stats?timeZone=Asia%2FHo_Chi_Minh")
	if stats.Total != (sharedCount{6, 1050}) || stats.ByKind["media"] != (sharedCount{2, 300}) || stats.ByKind["files"] != (sharedCount{1, 300}) || stats.ByKind["audio"] != (sharedCount{2, 450}) || stats.ByKind["links"] != (sharedCount{1, 0}) {
		t.Fatal(stats)
	}
	if len(stats.Months) != 2 || stats.Months[0].Month != "2026-02" || stats.Months[0].Total != (sharedCount{4, 1000}) || stats.Months[1].Total != (sharedCount{2, 50}) {
		t.Fatal(stats.Months)
	}
	utc := get(base + "/stats?timeZone=UTC")
	if utc.Total != stats.Total || utc.Months[0].Total != (sharedCount{2, 700}) || utc.Months[1].Total != (sharedCount{4, 350}) {
		t.Fatal(utc)
	}
	chStats := get(fmt.Sprintf("%s/stats?channelId=%d", base, channel))
	if chStats.Total != (sharedCount{1, 700}) {
		t.Fatal(chStats)
	}
	var legacy, voices sharedContentPage
	if err = json.Unmarshal(call(1, base+"?kind=files", 200), &legacy); err != nil || len(legacy.Items) != 2 {
		t.Fatal(legacy, err)
	}
	if err = json.Unmarshal(call(1, base+"?kind=audio", 200), &voices); err != nil || len(voices.Items) != 2 {
		t.Fatal(voices, err)
	}
	for _, item := range voices.Items {
		for _, a := range item.Attachments {
			if a.Kind != "audio" {
				t.Fatal("audio list leaked other attachment", a)
			}
		}
	}
	call(3, base+"/stats", 403)
	call(1, base+"/stats?timeZone=invalid%2Fzone", 400)
	call(1, base+"/stats?channelId=9223372036854775807", 404)

	// Blocking in either direction must exclude the same attachments.
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[1], ids[2])
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[2], ids[1])
	if reverse := get(base + "/stats?timeZone=Asia%2FHo_Chi_Minh"); reverse.Total != stats.Total {
		t.Fatal("reverse block changed statistics", reverse)
	}

	// Keep the database query itself permission-scoped even when an earlier
	// handler check ran before channel membership was revoked.
	var private int64
	if err = db.QueryRow(ctx, "INSERT INTO group_channels(conversation_id,name,created_by,private) VALUES($1,'private stats fixture',$2,true) RETURNING id", room, ids[0]).Scan(&private); err != nil {
		t.Fatal(err)
	}
	privateMsg := msg(0, "2026-02-01T00:00:00Z", "HTTPS://example.invalid/private", private)
	attach(privateMsg, "image", 1100)
	attach(privateMsg, "file", 1900)
	msg(0, "2026-02-01T00:00:00Z", "HTTPS:/not-a-link", private)
	msg(0, "2026-02-01T00:00:00Z", "foo://not-http", private)
	privateBlocked := msg(2, "2026-02-01T00:00:00Z", "https://example.invalid/blocked", private)
	attach(privateBlocked, "file", 999)
	privatePath := fmt.Sprintf("%s/stats?channelId=%d", base, private)
	assertSQLInvisible := func() {
		t.Helper()
		rows, err := db.Query(ctx, sharedStatsSQL, room, ids[1], private, "UTC", false)
		if err != nil {
			t.Fatal(err)
		}
		defer rows.Close()
		if rows.Next() {
			t.Fatal("private channel statistics leaked from SQL query")
		}
		if err := rows.Err(); err != nil {
			t.Fatal(err)
		}
	}
	call(1, privatePath, 404)
	assertSQLInvisible()
	exec("INSERT INTO group_channel_members(channel_id,conversation_id,user_id) VALUES($1,$2,$3)", private, room, ids[1])
	if visible := get(privatePath); visible.Total != (sharedCount{3, 3000}) || visible.ByKind["links"] != (sharedCount{1, 0}) {
		t.Fatal("private channel membership or link cardinality mismatch", visible)
	}
	exec("DELETE FROM group_channel_members WHERE channel_id=$1 AND user_id=$2", private, ids[1])
	call(1, privatePath, 404)
	assertSQLInvisible()
	exec("INSERT INTO group_channel_members(channel_id,conversation_id,user_id) VALUES($1,$2,$3)", private, room, ids[1])
	exec("UPDATE group_channels SET deleted_at=NOW() WHERE id=$1", private)
	call(1, privatePath, 404)
	assertSQLInvisible()

	// The legacy YYYY-MM key does not distinguish BC from AD. If both
	// timestamps format to the same key, their totals must still combine.
	var historical int64
	if err = db.QueryRow(ctx, "INSERT INTO group_channels(conversation_id,name,created_by) VALUES($1,'historical stats fixture',$2) RETURNING id", room, ids[0]).Scan(&historical); err != nil {
		t.Fatal(err)
	}
	attach(msg(0, "0001-01-15 00:00:00+00 BC", "", historical), "file", 2)
	attach(msg(0, "0001-01-15 00:00:00+00 AD", "", historical), "file", 3)
	history := get(fmt.Sprintf("%s/stats?channelId=%d", base, historical))
	if len(history.Months) != 1 || history.Months[0].Month != "0001-01" || history.Total != (sharedCount{2, 5}) {
		t.Fatal("formatted month key must preserve legacy aggregation", history)
	}

	// Individual attachment sizes stay within real upload limits, but a
	// member's accumulated statistics must not overflow 32-bit totals.
	var large int64
	if err = db.QueryRow(ctx, "INSERT INTO group_channels(conversation_id,name,created_by,private) VALUES($1,'large stats fixture',$2,true) RETURNING id", room, ids[0]).Scan(&large); err != nil {
		t.Fatal(err)
	}
	var videoIDs []int64
	for i := 0; i < 30; i++ {
		when := "2026-01-31T16:00:00Z"
		if i >= 15 {
			when = "2026-01-31T18:00:00Z"
		}
		id := msg(0, when, "large video metadata", large)
		videoIDs = append(videoIDs, id)
		attach(id, "video", mediax.MaxVideoBytes)
	}
	attach(msg(0, "2026-02-01T00:00:00Z", "file metadata", large), "file", 17)
	largePath := fmt.Sprintf("%s/stats?channelId=%d", base, large)
	call(1, largePath, 404)
	exec("INSERT INTO group_channel_members(channel_id,conversation_id,user_id) VALUES($1,$2,$3)", large, room, ids[1])
	const halfBytes = int64(15 * mediax.MaxVideoBytes)
	const allBytes = int64(30 * mediax.MaxVideoBytes)
	largeLocal := get(largePath + "&timeZone=Asia%2FHo_Chi_Minh")
	if largeLocal.Total != (sharedCount{31, allBytes + 17}) || largeLocal.ByKind["media"] != (sharedCount{30, allBytes}) ||
		len(largeLocal.Months) != 2 || largeLocal.Months[0].Month != "2026-02" || largeLocal.Months[0].Total != (sharedCount{16, halfBytes + 17}) || largeLocal.Months[1].Month != "2026-01" || largeLocal.Months[1].Total != (sharedCount{15, halfBytes}) {
		t.Fatal("local large aggregate overflow or misplaced month", largeLocal)
	}
	largeUTC := get(largePath + "&timeZone=UTC")
	if largeUTC.Total != largeLocal.Total || len(largeUTC.Months) != 2 || largeUTC.Months[0].Total != (sharedCount{1, 17}) || largeUTC.Months[1].Total != (sharedCount{30, allBytes}) {
		t.Fatal("UTC large aggregate overflow or misplaced month", largeUTC)
	}
	// Reconcile the aggregate with the actual gallery pages, across both
	// partial and exact-full terminal pages. Equal timestamps must not lose
	// or duplicate messages; size totals require 64-bit arithmetic.
	for _, limit := range []int{7, 15, 50} {
		path := fmt.Sprintf("%s?channelId=%d&kind=media&limit=%d", base, large, limit)
		var total sharedCount
		var before int64
		for offset := 0; ; {
			request := path
			if before != 0 {
				request += fmt.Sprintf("&before=%d", before)
			}
			var page sharedContentPage
			if err := json.Unmarshal(call(1, request, 200), &page); err != nil {
				t.Fatal(err)
			}
			end := min(offset+limit, len(videoIDs))
			if len(page.Items) != end-offset {
				t.Fatalf("limit %d offset %d: got %d want %d videos", limit, offset, len(page.Items), end-offset)
			}
			for i, item := range page.Items {
				wantID := videoIDs[len(videoIDs)-1-offset-i]
				if item.ID != wantID || item.ConversationID != room || item.ChannelID != large || item.SenderID != ids[0] || item.Text != "large video metadata" || len(item.Attachments) != 1 {
					t.Fatalf("gallery projection mismatch at offset %d", offset+i)
				}
				a := item.Attachments[0]
				if a.ID <= 0 || a.Kind != "video" || a.Name != "fixture" || a.SizeBytes != mediax.MaxVideoBytes || a.ContentType != "application/octet-stream" {
					t.Fatalf("gallery media metadata mismatch at offset %d", offset+i)
				}
				total = addSharedCount(total, sharedCount{1, a.SizeBytes})
			}
			offset = end
			if len(page.Items) < limit {
				if page.NextBefore != nil || offset != len(videoIDs) {
					t.Fatal("gallery terminal cursor or count mismatch")
				}
				break
			}
			if page.NextBefore == nil || *page.NextBefore != page.Items[len(page.Items)-1].ID {
				t.Fatal("gallery continuation cursor mismatch")
			}
			before = *page.NextBefore
		}
		if total != largeLocal.ByKind["media"] {
			t.Fatalf("gallery limit %d total %+v, stats %+v", limit, total, largeLocal.ByKind["media"])
		}
	}
	exec("DELETE FROM group_channel_members WHERE channel_id=$1 AND user_id=$2", large, ids[1])
	call(1, largePath, 404)
	if after := get(base + "/stats?timeZone=Asia%2FHo_Chi_Minh"); after.Total != stats.Total {
		t.Fatal("private channel size leaked into main channel total")
	}
	for _, query := range []string{"channelId=-1", "channelId=abc", "timeZone=Local", "timeZone=" + strings.Repeat("x", 65)} {
		call(1, base+"/stats?"+query, 400)
	}

	exec("UPDATE conversation_members SET locked_at=NOW() WHERE conversation_id=$1 AND user_id=$2", room, ids[1])
	call(1, base+"/stats", 423)
	call(1, base+"?kind=audio", 423)
}

func TestSharedStatsExplain100k(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("disposable PostgreSQL required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 120*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	tx, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(ctx)
	name := fmt.Sprintf("statsbench_%d", time.Now().UnixNano())
	var user, room int64
	if err = tx.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&user); err != nil {
		t.Fatal(err)
	}
	if err = tx.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','benchmark fixture',$1) RETURNING id", user).Scan(&room); err != nil {
		t.Fatal(err)
	}
	if _, err = tx.Exec(ctx, "INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner')", room, user); err != nil {
		t.Fatal(err)
	}
	tag, err := tx.Exec(ctx, `WITH inserted AS (INSERT INTO messages(conversation_id,user_id,text,created_at)
 SELECT $1,$2,'',TIMESTAMPTZ '2026-12-01' FROM generate_series(1,100000) RETURNING id)
 INSERT INTO message_attachments(message_id,storage_ref,original_name,content_type,size_bytes,kind)
 SELECT id,'fixture-'||id::text,'fixture.pdf','application/pdf',1024,'file' FROM inserted`, room, user)
	if err != nil || tag.RowsAffected() != 100000 {
		t.Fatal("benchmark fixture", tag, err)
	}
	if _, err = tx.Exec(ctx, "ANALYZE messages; ANALYZE message_attachments"); err != nil {
		t.Fatal(err)
	}
	var raw []byte
	if err = tx.QueryRow(ctx, "EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) "+sharedStatsSQL, room, user, int64(0), "Asia/Ho_Chi_Minh", false).Scan(&raw); err != nil {
		t.Fatal(err)
	}
	var explain []struct {
		Execution float64 `json:"Execution Time"`
		Planning  float64 `json:"Planning Time"`
		Plan      struct {
			Node        string `json:"Node Type"`
			Rows        int64  `json:"Actual Rows"`
			Hits        int64  `json:"Shared Hit Blocks"`
			Reads       int64  `json:"Shared Read Blocks"`
			TempRead    int64  `json:"Temp Read Blocks"`
			TempWritten int64  `json:"Temp Written Blocks"`
		}
	}
	if err = json.Unmarshal(raw, &explain); err != nil || len(explain) != 1 {
		t.Fatal(err)
	}
	x := explain[0]
	t.Logf("EXPLAIN_100K execution_ms=%.3f planning_ms=%.3f root=%s rows=%d shared_hit=%d shared_read=%d temp_read=%d temp_written=%d", x.Execution, x.Planning, x.Plan.Node, x.Plan.Rows, x.Plan.Hits, x.Plan.Reads, x.Plan.TempRead, x.Plan.TempWritten)
	t.Logf("EXPLAIN_100K_JSON %s", raw)
	var month, kind string
	var n, bytes int64
	if err = tx.QueryRow(ctx, sharedStatsSQL, room, user, int64(0), "Asia/Ho_Chi_Minh", false).Scan(&month, &kind, &n, &bytes); err != nil || n != 100000 || bytes != 102400000 || kind != "files" {
		t.Fatal(month, kind, n, bytes, err)
	}
	// All benchmark rows are rolled back, including the fixture user.
}
