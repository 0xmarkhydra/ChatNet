package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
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
	s := &server{db: f.db, redis: f.rdb}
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
	otherToken, e := authx.Sign("travel-import-volume", other, name, name)
	if e != nil {
		t.Fatal(e)
	}
	const path = "/api/feed/travel/me/memories"
	mux := http.NewServeMux()
	mux.HandleFunc("POST "+path, s.saveTravelMemories)
	mux.HandleFunc("GET "+path, s.listTravelMemories)
	mux.HandleFunc("DELETE "+path+"/{id}", s.deleteTravelMemory)
	handler := authx.Middleware("travel-import-volume", mux)
	sub := f.rdb.Subscribe(ctx, authx.UserChannel(f.user), authx.UserChannel(other))
	defer sub.Close()
	for range 2 {
		if _, e = sub.Receive(ctx); e != nil {
			t.Fatal(e)
		}
	}
	events := sub.Channel()
	event := func(t *testing.T, n int) {
		t.Helper()
		for range n {
			select {
			case m := <-events:
				if m.Channel != authx.UserChannel(f.user) || m.Payload != `{"type":"travel.updated","conversationId":0,"travelScope":"resources"}` {
					t.Fatalf("wrong recipient/event %v", m)
				}
			case <-time.After(2 * time.Second):
				t.Fatal("missing album event")
			}
		}
		select {
		case m := <-events:
			t.Fatalf("unexpected event %v", m)
		case <-time.After(80 * time.Millisecond):
		}
	}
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
