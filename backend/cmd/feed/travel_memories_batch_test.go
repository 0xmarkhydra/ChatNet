package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/mediax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
)

func memoryBatchFiles(user int64, n int, prefix string) []mediax.Attachment {
	files := make([]mediax.Attachment, n)
	for i := range files {
		ext, mime, kind := ".jpg", "image/jpeg", "image"
		if i%2 == 1 {
			ext, mime, kind = ".mp4", "video/mp4", "video"
		}
		files[i] = mediax.Attachment{StorageRef: fmt.Sprintf("s3://album/chatnet/feed/%d/%s-%02d%s", user, prefix, i, ext), Name: fmt.Sprintf("Kỷ niệm %02d%s", i, ext), ContentType: mime, Kind: kind, SizeBytes: 123}
	}
	return files
}

var errTravelMemoryConflict = errors.New("memory already exists")

// Mirror the current write statement to benchmark database work separately from storage HEADs.
func insertTravelMemoriesScalar(ctx context.Context, tx pgx.Tx, user int64, place string, files []mediax.Attachment) error {
	for _, file := range files {
		id := uuid.NewSHA1(uuid.NameSpaceURL, []byte(file.StorageRef)).String()
		tag, e := tx.Exec(ctx, `INSERT INTO travel_memories(user_id,id,place,media) VALUES($1,$2,$3,$4::jsonb)
   ON CONFLICT(user_id,id) DO UPDATE SET place=EXCLUDED.place
   WHERE travel_memories.place=EXCLUDED.place AND travel_memories.media=EXCLUDED.media`, user, id, place, file)
		if e != nil {
			return e
		}
		if tag.RowsAffected() != 1 {
			return errTravelMemoryConflict
		}
	}
	return nil
}

func assertMemoryBatch(t *testing.T, f *importVolumeFixture, place string, files []mediax.Attachment) map[string]time.Time {
	t.Helper()
	want := map[string]mediax.Attachment{}
	for _, file := range files {
		want[uuid.NewSHA1(uuid.NameSpaceURL, []byte(file.StorageRef)).String()] = file
	}
	rows, e := f.db.Query(f.ctx, "SELECT id::text,place,media,created_at FROM travel_memories WHERE user_id=$1", f.user)
	if e != nil {
		t.Fatal(e)
	}
	defer rows.Close()
	times := map[string]time.Time{}
	for rows.Next() {
		var id, p string
		var media mediax.Attachment
		var created time.Time
		if e = rows.Scan(&id, &p, &media, &created); e != nil {
			t.Fatal(e)
		}
		expected, ok := want[id]
		if !ok || p != place || media != expected {
			t.Fatalf("unexpected row %s %q %+v", id, p, media)
		}
		times[id] = created
	}
	if e = rows.Err(); e != nil || len(times) != len(want) {
		t.Fatalf("stored %d want %d: %v", len(times), len(want), e)
	}
	return times
}

func TestTravelMemoriesBatchIntegration(t *testing.T) {
	f := newImportVolumeFixture(t)
	ctx, cancel := context.WithTimeout(f.ctx, 30*time.Second)
	defer cancel()
	const secret = "travel-import-volume"
	s := &server{db: f.db, redis: f.rdb, jwtSecret: secret}
	configureAlbumTestStore(t, s)
	name := fmt.Sprintf("memory_other_%d", time.Now().UnixNano())
	var other int64
	if e := f.db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&other); e != nil {
		t.Fatal(e)
	}
	t.Cleanup(func() {
		if _, e := f.db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", other); e != nil {
			t.Error(e)
		}
	})
	var ownerName string
	if e := f.db.QueryRow(ctx, "SELECT username FROM users WHERE id=$1", f.user).Scan(&ownerName); e != nil {
		t.Fatal(e)
	}
	var sessionKeys []string
	startBucket := time.Now().Unix() / 60
	t.Cleanup(func() {
		c, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		for bucket := startBucket; bucket <= time.Now().Unix()/60; bucket++ {
			for _, uid := range []int64{f.user, other} {
				for _, scope := range []string{"travel-memories-read", "travel-memories-write"} {
					sessionKeys = append(sessionKeys, fmt.Sprintf("chatnet:rate:feed:%s:%d:%d", scope, bucket, uid))
				}
			}
		}
		if len(sessionKeys) > 0 {
			if e := f.rdb.Del(c, sessionKeys...).Err(); e != nil {
				t.Error(e)
			}
		}
	})
	device := func(uid int64, name string) string {
		t.Helper()
		sid := uuid.NewString()
		keys := []string{fmt.Sprintf("chatnet:auth:session:active:%d:%s", uid, sid), fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", uid, sid)}
		if n, e := f.rdb.Exists(ctx, keys...).Result(); e != nil || n != 0 {
			t.Fatalf("fixture session collision %d: %v", n, e)
		}
		sessionKeys = append(sessionKeys, keys...)
		if _, e := f.db.Exec(ctx, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", name+sid, uid, sid); e != nil {
			t.Fatal(e)
		}
		token, e := authx.Sign(secret, uid, name, name, sid)
		if e != nil {
			t.Fatal(e)
		}
		return token
	}
	f.token = device(f.user, ownerName)
	secondToken := device(f.user, ownerName)
	otherToken := device(other, name)
	var e error
	const path = "/api/feed/travel/me/memories"
	mux := http.NewServeMux()
	mux.HandleFunc("POST "+path, s.saveTravelMemories)
	mux.HandleFunc("GET "+path, s.listTravelMemories)
	mux.HandleFunc("DELETE "+path+"/{id}", s.deleteTravelMemory)
	handler := authx.CachedSessionMiddleware(secret, f.db, f.rdb, mux)
	sub := f.rdb.Subscribe(ctx, authx.UserChannel(f.user), authx.UserChannel(other))
	defer sub.Close()
	for range 2 {
		if _, e = sub.Receive(ctx); e != nil {
			t.Fatal(e)
		}
	}
	eventFor := func(t *testing.T, n int, recipient int64) {
		t.Helper()
		// Album invalidations are published synchronously before returning.
		// A marker also covers both concurrent responses after they complete.
		marker := "album-fixture-" + uuid.NewString()
		markerChannel := authx.UserChannel(f.user)
		wait, stop := context.WithTimeout(ctx, 2*time.Second)
		defer stop()
		if count, e := f.rdb.Publish(wait, markerChannel, marker).Result(); e != nil || count != 1 {
			t.Fatalf("album marker subscribers=%d: %v", count, e)
		}
		seen := 0
		for {
			m, e := sub.ReceiveMessage(wait)
			if e != nil {
				t.Fatal("missing album marker or event", e)
			}
			if m.Channel == markerChannel && m.Payload == marker {
				break
			}
			if m.Channel != authx.UserChannel(recipient) || m.Payload != `{"type":"travel.updated","conversationId":0,"travelScope":"resources"}` {
				t.Fatalf("wrong recipient/event %v", m)
			}
			seen++
		}
		if seen != n {
			t.Fatalf("album event count %d want %d", seen, n)
		}
	}
	event := func(t *testing.T, n int) { t.Helper(); eventFor(t, n, f.user) }
	req := func(token, method, url, body string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, url, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, r)
		return w
	}
	body := func(place string, files []mediax.Attachment) string {
		inputs := make([]mediax.AttachmentInput, len(files))
		for i, a := range files {
			inputs[i] = mediax.AttachmentInput{Name: a.Name, StorageRef: a.StorageRef}
		}
		data, e := json.Marshal(map[string]any{"place": place, "attachments": inputs})
		if e != nil {
			t.Fatal(e)
		}
		return string(data)
	}
	send := func(t *testing.T, token, place string, files []mediax.Attachment, status int) {
		t.Helper()
		w := req(token, "POST", path, body(place, files))
		if w.Code != status {
			t.Fatalf("album status %d want %d: %s", w.Code, status, w.Body.String())
		}
	}
	place := "Hà Nội"
	peerFiles := memoryBatchFiles(other, 1, "peer")
	send(t, otherToken, "Peer private album", peerFiles, 204)
	eventFor(t, 1, other)
	original := memoryBatchFiles(f.user, 12, "original")
	send(t, f.token, place, original, 204)
	event(t, 1)
	times := assertMemoryBatch(t, f, place, original)
	send(t, f.token, place, original, 204)
	event(t, 1)
	for id, at := range assertMemoryBatch(t, f, place, original) {
		if !at.Equal(times[id]) {
			t.Fatal("retry changed created_at")
		}
	}
	for _, tc := range []struct {
		name, place string
		files       []mediax.Attachment
	}{
		{"empty", place, nil},
		{"over-limit", place, memoryBatchFiles(f.user, 13, "oversize")},
		{"duplicate", place, []mediax.Attachment{original[0], original[0]}},
		{"blank-place", "  ", original[:1]},
		{"long-place", strings.Repeat("ế", 121), original[:1]},
		{"control-place", "Hanoi\x00", original[:1]},
	} {
		t.Run(tc.name, func(t *testing.T) {
			send(t, f.token, tc.place, tc.files, 400)
			event(t, 0)
			assertMemoryBatch(t, f, place, original)
		})
	}
	// Two overlapping concurrent replays must preserve exactly one row per upload.
	raw := body(place, original)
	results := make(chan *httptest.ResponseRecorder, 2)
	for range 2 {
		go func() { results <- req(f.token, "POST", path, raw) }()
	}
	for range 2 {
		if w := <-results; w.Code != 204 {
			t.Fatalf("concurrent retry %d: %s", w.Code, w.Body.String())
		}
	}
	event(t, 2)
	assertMemoryBatch(t, f, place, original)
	send(t, otherToken, place, original, 400)
	event(t, 0)
	if w := req(otherToken, "GET", path, ""); w.Code != 200 || strings.Contains(w.Body.String(), place) {
		t.Fatal("cross-account album leak")
	}
	id := uuid.NewSHA1(uuid.NameSpaceURL, []byte(original[0].StorageRef)).String()
	if w := req(otherToken, "DELETE", path+"/"+id, ""); w.Code != 204 {
		t.Fatalf("unexpected delete %d", w.Code)
	}
	event(t, 0)
	assertMemoryBatch(t, f, place, original)
	// Conflicts on an early or late item must roll back all new rows.
	fresh := memoryBatchFiles(f.user, 10, "new")
	for _, position := range []int{0, 5, 9} {
		mixed := slices.Clone(fresh)
		mixed[position] = original[0]
		send(t, f.token, "Tokyo", mixed, 409)
		event(t, 0)
		assertMemoryBatch(t, f, place, original)
	}
	changed := slices.Clone(original)
	changed[7].Name = "different.mp4"
	send(t, f.token, place, changed, 409)
	event(t, 0)
	assertMemoryBatch(t, f, place, original)
	// Force a deterministic database failure on a late row. A conflicting first
	// item must win over the later exception, just like the original loop.
	trigger := `CREATE FUNCTION memory_batch_reject() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF NEW.media->>'storageRef' LIKE '%/new-09.mp4' THEN RAISE EXCEPTION 'fixture'; END IF; RETURN NEW; END $$;
 CREATE TRIGGER memory_batch_reject BEFORE INSERT ON travel_memories FOR EACH ROW EXECUTE FUNCTION memory_batch_reject()`
	if _, e = f.db.Exec(ctx, trigger); e != nil {
		t.Fatal(e)
	}
	drop := func() {
		t.Helper()
		if _, e = f.db.Exec(context.Background(), "DROP TRIGGER IF EXISTS memory_batch_reject ON travel_memories; DROP FUNCTION IF EXISTS memory_batch_reject()"); e != nil {
			t.Error(e)
		}
	}
	t.Cleanup(drop)
	send(t, f.token, place, fresh, 503)
	event(t, 0)
	assertMemoryBatch(t, f, place, original)
	mixed := slices.Clone(fresh)
	mixed[0] = original[0]
	send(t, f.token, "Tokyo", mixed, 409)
	event(t, 0)
	assertMemoryBatch(t, f, place, original)
	drop()
	send(t, f.token, place, fresh, 204)
	event(t, 1)
	assertMemoryBatch(t, f, place, append(original, fresh...))
	boundary := memoryBatchFiles(f.user, 1, "boundary")
	longPlace := strings.Repeat("ế", 120)
	send(t, f.token, " "+longPlace+" ", boundary, 204)
	event(t, 1)
	boundaryID := uuid.NewSHA1(uuid.NameSpaceURL, []byte(boundary[0].StorageRef)).String()
	var storedPlace string
	var mediaMatches bool
	if e = f.db.QueryRow(ctx, "SELECT place,media=$3::jsonb FROM travel_memories WHERE user_id=$1 AND id=$2", f.user, boundaryID, boundary[0]).Scan(&storedPlace, &mediaMatches); e != nil || storedPlace != longPlace || !mediaMatches {
		t.Fatalf("boundary mismatch: %v", e)
	}
	snapshot := func(uid int64, exclude []string) string {
		t.Helper()
		var rows string
		if e := f.db.QueryRow(ctx, `SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY id),'[]'::jsonb)::text FROM travel_memories m WHERE user_id=$1 AND NOT (id=ANY(COALESCE($2::uuid[],'{}'::uuid[])))`, uid, exclude).Scan(&rows); e != nil {
			t.Fatal(e)
		}
		return rows
	}
	view := func(token string) []travelAlbumItem {
		t.Helper()
		var page struct {
			Items      []travelAlbumItem
			NextCursor *string
		}
		w := req(token, "GET", path+"?limit=50", "")
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &page) != nil || page.NextCursor != nil {
			t.Fatal("album view unavailable", w.Code)
		}
		for i := range page.Items {
			if page.Items[i].Media.URL == "" {
				t.Fatal("missing album URL")
			}
			page.Items[i].Media.URL = "" // Signed URLs may legitimately renew.
		}
		return page.Items
	}
	views := func() []string {
		t.Helper()
		var out []string
		for _, token := range []string{f.token, secondToken, otherToken} {
			buf, e := json.Marshal(view(token))
			if e != nil {
				t.Fatal(e)
			}
			out = append(out, string(buf))
		}
		if out[0] != out[1] {
			t.Fatal("owner devices disagree")
		}
		return out
	}
	exec := func(q string) {
		t.Helper()
		if _, e := f.db.Exec(ctx, q); e != nil {
			t.Fatal(e)
		}
	}
	fault := func(action, predicate string, attempt func()) {
		t.Helper()
		before, foreign, beforeViews := snapshot(f.user, nil), snapshot(other, nil), views()
		ident := fmt.Sprintf("album_commit_fixture_%d", f.user)
		exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture album commit fault'; END $$")
		defer func() {
			if _, e := f.db.Exec(context.Background(), "DROP FUNCTION "+ident+"()"); e != nil {
				t.Error(e)
			}
		}()
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON travel_memories DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", ident, action, predicate, ident))
		defer func() {
			if _, e := f.db.Exec(context.Background(), "DROP TRIGGER "+ident+" ON travel_memories"); e != nil {
				t.Error(e)
			}
		}()
		attempt()
		if snapshot(f.user, nil) != before || snapshot(other, nil) != foreign || !slices.Equal(views(), beforeViews) {
			t.Fatal("album commit failure changed durable rows or device views")
		}
		event(t, 0)
	}
	foreign := snapshot(other, nil)
	if len(view(otherToken)) != 1 {
		t.Fatal("peer fixture missing")
	}
	keep := snapshot(f.user, nil)
	commitFiles := memoryBatchFiles(f.user, 3, "commit")
	newIDs := make([]string, len(commitFiles))
	for i, file := range commitFiles {
		newIDs[i] = uuid.NewSHA1(uuid.NameSpaceURL, []byte(file.StorageRef)).String()
	}
	fault("INSERT", fmt.Sprintf("NEW.user_id=%d AND NEW.id='%s'::uuid", f.user, newIDs[2]), func() { send(t, f.token, place, commitFiles, 503) })
	send(t, secondToken, place, commitFiles, 204)
	event(t, 1)
	if snapshot(f.user, newIDs) != keep || snapshot(other, nil) != foreign {
		t.Fatal("album retry altered existing data")
	}
	got := view(secondToken)
	want := map[string]mediax.Attachment{}
	for i, id := range newIDs {
		want[id] = commitFiles[i]
	}
	for _, item := range got {
		if file, ok := want[item.ID]; ok {
			if item.Media != file || item.Place != place {
				t.Fatal("retry metadata mismatch")
			}
			delete(want, item.ID)
		}
	}
	if len(want) != 0 || len(got) != 26 {
		t.Fatalf("retry album items=%d missing=%d", len(got), len(want))
	}
	views()
	retried := snapshot(f.user, nil)
	send(t, f.token, place, commitFiles, 204)
	event(t, 1)
	if snapshot(f.user, nil) != retried {
		t.Fatal("album replay changed rows/timestamps")
	}
	target := newIDs[0]
	fault("DELETE", fmt.Sprintf("OLD.user_id=%d AND OLD.id='%s'::uuid", f.user, target), func() {
		if w := req(f.token, "DELETE", path+"/"+target, ""); w.Code != 503 {
			t.Fatalf("delete fault status %d", w.Code)
		}
	})
	expected := snapshot(f.user, []string{target})
	if w := req(secondToken, "DELETE", path+"/"+target, ""); w.Code != 204 {
		t.Fatalf("delete retry status %d", w.Code)
	}
	event(t, 1)
	if snapshot(f.user, nil) != expected || snapshot(other, nil) != foreign || len(view(f.token)) != 25 {
		t.Fatal("delete retry altered unrelated album entries")
	}
	views()
	if w := req(f.token, "DELETE", path+"/"+target, ""); w.Code != 204 {
		t.Fatalf("delete replay status %d", w.Code)
	}
	event(t, 0)
	if snapshot(f.user, nil) != expected {
		t.Fatal("delete replay changed rows")
	}
	t.Run("album_cursor_across_devices", func(t *testing.T) {
		want := view(f.token)
		if len(want) != 25 {
			t.Fatal("unexpected fixture size", len(want))
		}
		tied := false
		for i := 1; i < len(want); i++ {
			a, b := want[i-1], want[i]
			if a.CreatedAt.Before(b.CreatedAt) || (a.CreatedAt.Equal(b.CreatedAt) && a.ID <= b.ID) {
				t.Fatal("album order not stable")
			}
			tied = tied || a.CreatedAt.Equal(b.CreatedAt)
		}
		if !tied {
			t.Fatal("fixture must exercise equal timestamps")
		}
		cursor := ""
		var all []travelAlbumItem
		for i, count := range []int{7, 7, 7, 4} {
			token := []string{f.token, secondToken}[i%2]
			pageURL := path + "?limit=7"
			if cursor != "" {
				pageURL += "&after=" + url.QueryEscape(cursor)
			}
			var page struct {
				Items      []travelAlbumItem
				NextCursor *string
			}
			w := req(token, "GET", pageURL, "")
			if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &page) != nil || len(page.Items) != count {
				t.Fatalf("album page %d: status %d items %d want %d", i, w.Code, len(page.Items), count)
			}
			for j := range page.Items {
				if page.Items[j].Media.URL == "" {
					t.Fatal("missing album media URL")
				}
				page.Items[j].Media.URL = ""
			}
			all = append(all, page.Items...)
			if i == 3 {
				if page.NextCursor != nil {
					t.Fatal("terminal page has another cursor")
				}
			} else {
				last := page.Items[count-1]
				cursor = last.CreatedAt.UTC().Format(time.RFC3339Nano) + "/" + last.ID
				if page.NextCursor == nil || *page.NextCursor != cursor {
					t.Fatal("cursor must use last returned timestamp and ID")
				}
			}
		}
		if !slices.Equal(all, want) {
			t.Fatal("paginated albums changed order, metadata, or membership")
		}
		if snapshot(f.user, nil) != expected || snapshot(other, nil) != foreign {
			t.Fatal("paginated reads changed stored albums")
		}
		event(t, 0)
	})
}

func BenchmarkTravelMemoriesBatch(b *testing.B) {
	f := newImportVolumeFixture(b)
	for _, n := range []int{1, 5, 10, 12} {
		for _, mode := range []string{"fresh", "replay", "mixed", "conflict"} {
			if n == 1 && mode == "mixed" {
				continue
			}
			b.Run(fmt.Sprintf("%d/%s", n, mode), func(b *testing.B) {
				files := memoryBatchFiles(f.user, n, fmt.Sprintf("%d-%s", n, mode))
				tx, e := f.db.Begin(f.ctx)
				if e != nil {
					b.Fatal(e)
				}
				seed := 0
				place := "Hanoi"
				expectedConflict := false
				switch mode {
				case "replay":
					seed = n
				case "mixed":
					seed = n / 2
				case "conflict":
					seed = n
					expectedConflict = true
				}
				if seed > 0 {
					if e = insertTravelMemoriesScalar(f.ctx, tx, f.user, place, files[:seed]); e != nil {
						_ = tx.Rollback(f.ctx)
						b.Fatal(e)
					}
				}
				if e = tx.Commit(f.ctx); e != nil {
					b.Fatal(e)
				}
				if expectedConflict {
					place = "Tokyo"
				}
				for _, v := range []struct {
					name string
					fn   func(context.Context, pgx.Tx, int64, string, []mediax.Attachment) error
				}{{"scalar", insertTravelMemoriesScalar}, {"binary-candidate", insertTravelMemoriesBinaryCandidate}} {
					b.Run(v.name, func(b *testing.B) {
						lat := make([]int64, b.N)
						var queries int64
						b.ReportAllocs()
						b.ResetTimer()
						for i := range lat {
							b.StopTimer()
							tx, e := f.db.Begin(f.ctx)
							if e != nil {
								b.Fatal(e)
							}
							f.trace.queries.Store(0)
							b.StartTimer()
							start := time.Now()
							e = v.fn(f.ctx, tx, f.user, place, files)
							lat[i] = time.Since(start).Nanoseconds()
							b.StopTimer()
							queries += f.trace.queries.Load()
							if expectedConflict && !errors.Is(e, errTravelMemoryConflict) || !expectedConflict && e != nil {
								_ = tx.Rollback(f.ctx)
								b.Fatal(e)
							}
							if e = tx.Rollback(f.ctx); e != nil {
								b.Fatal(e)
							}
							b.StartTimer()
						}
						b.StopTimer()
						slices.Sort(lat)
						b.ReportMetric(float64(queries)/float64(b.N), "sql-queries/op")
						for _, q := range []int{50, 95, 99} {
							b.ReportMetric(float64(lat[(q*b.N+99)/100-1]), fmt.Sprintf("p%d-ns", q))
						}
					})
				}
			})
		}
	}
}

// Alternate old and new on identical data to limit host-load bias.
func BenchmarkTravelMemoriesBatchPaired(b *testing.B) {
	f := newImportVolumeFixture(b)
	methods := []func(context.Context, pgx.Tx, int64, string, []mediax.Attachment) error{insertTravelMemoriesScalar, insertTravelMemoriesBinaryCandidate}
	for _, n := range []int{1, 5, 10, 12} {
		for _, mode := range []string{"fresh", "replay", "mixed", "conflict"} {
			if n == 1 && mode == "mixed" {
				continue
			}
			b.Run(fmt.Sprintf("%d/%s", n, mode), func(b *testing.B) {
				files := memoryBatchFiles(f.user, n, fmt.Sprintf("paired-%d-%s", n, mode))
				seed := 0
				place := "Hanoi"
				conflict := false
				switch mode {
				case "replay":
					seed = n
				case "mixed":
					seed = n / 2
				case "conflict":
					seed = n
					conflict = true
				}
				if seed > 0 {
					tx, e := f.db.Begin(f.ctx)
					if e != nil {
						b.Fatal(e)
					}
					if e = insertTravelMemoriesScalar(f.ctx, tx, f.user, place, files[:seed]); e != nil {
						_ = tx.Rollback(f.ctx)
						b.Fatal(e)
					}
					if e = tx.Commit(f.ctx); e != nil {
						b.Fatal(e)
					}
				}
				if conflict {
					place = "Tokyo"
				}
				lat := [2][]int64{make([]int64, b.N), make([]int64, b.N)}
				b.ResetTimer()
				for i := range b.N {
					for offset := range 2 {
						which := (i + offset) % 2
						tx, e := f.db.Begin(f.ctx)
						if e != nil {
							b.Fatal(e)
						}
						start := time.Now()
						e = methods[which](f.ctx, tx, f.user, place, files)
						lat[which][i] = time.Since(start).Nanoseconds()
						if conflict && !errors.Is(e, errTravelMemoryConflict) || !conflict && e != nil {
							_ = tx.Rollback(f.ctx)
							b.Fatal(e)
						}
						if e = tx.Rollback(f.ctx); e != nil {
							b.Fatal(e)
						}
					}
				}
				b.StopTimer()
				for i, name := range []string{"old", "new"} {
					var sum int64
					for _, v := range lat[i] {
						sum += v
					}
					slices.Sort(lat[i])
					b.ReportMetric(float64(sum)/float64(b.N), name+"-mean-ns")
					for _, q := range []int{50, 95, 99} {
						b.ReportMetric(float64(lat[i][(q*b.N+99)/100-1]), fmt.Sprintf("%s-p%d-ns", name, q))
					}
				}
			})
		}
	}
}

// Experimental variant retained only for reproducible comparison; it is not used by the service.
func insertTravelMemoriesBinaryCandidate(ctx context.Context, tx pgx.Tx, user int64, place string, files []mediax.Attachment) error {
	for i := range files {
		file := &files[i]
		// A retry with the same upload must not create a second album entry.
		id := pgtype.UUID{Bytes: uuid.NewSHA1(uuid.NameSpaceURL, []byte(file.StorageRef)), Valid: true}
		tag, err := tx.Exec(ctx, `INSERT INTO travel_memories(user_id,id,place,media) VALUES($1,$2,$3,$4::jsonb)
   ON CONFLICT(user_id,id) DO UPDATE SET place=EXCLUDED.place
   WHERE travel_memories.place=EXCLUDED.place AND travel_memories.media=EXCLUDED.media`, user, id, place, file)
		if err != nil {
			return err
		}
		if tag.RowsAffected() != 1 {
			return errTravelMemoryConflict
		}
	}
	return nil
}
