package main

import (
	"archive/zip"
	"bytes"
	"context"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"math/rand"
	"net"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// The worker claims the global queue, so this scenario owns a SQL schema.
// A missed lease or failed replacement commit must not discard a ready archive.
func TestDataExportLeaseReplacementIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("disposable PostgreSQL required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal("invalid test database configuration")
	}
	local := func(host string) bool { return host == "localhost" || net.ParseIP(host).IsLoopback() }
	if (!strings.HasPrefix(cfg.ConnConfig.Database, "test_") && cfg.ConnConfig.Database != "chatnet_it") || !local(cfg.ConnConfig.Host) {
		t.Fatal("export fixture requires local disposable database")
	}
	for _, fallback := range cfg.ConnConfig.Fallbacks {
		if !local(fallback.Host) {
			t.Fatal("export fixture requires local database fallbacks")
		}
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	admin, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer admin.Close()
	var actual string
	if err = admin.QueryRow(ctx, "SELECT current_database()").Scan(&actual); err != nil || actual != cfg.ConnConfig.Database {
		t.Fatal("export fixture database mismatch")
	}
	schema := "export_lease_" + strings.ReplaceAll(uuid.NewString(), "-", "")
	ident := pgx.Identifier{schema}.Sanitize()
	if _, err = admin.Exec(ctx, "CREATE SCHEMA "+ident); err != nil {
		t.Fatal(err)
	}
	defer func() {
		drop, stop := context.WithTimeout(context.Background(), 15*time.Second)
		defer stop()
		if _, err := admin.Exec(drop, "DROP SCHEMA "+ident+" CASCADE"); err != nil {
			t.Error("drop owned export fixture:", err)
		}
	}()
	isolated := cfg.Copy()
	isolated.ConnConfig.RuntimeParams["search_path"] = schema
	// Separate holder, archive writer, snapshot reader, and lock observer.
	isolated.MaxConns = max(isolated.MaxConns, 4)
	db, err := pgxpool.NewWithConfig(ctx, isolated)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = db.QueryRow(ctx, "SELECT current_schema()").Scan(&actual); err != nil || actual != schema {
		t.Fatal("export fixture schema mismatch")
	}
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	var a, b int64
	for i, id := range []*int64{&a, &b} {
		name := fmt.Sprintf("lease_owner_%d", i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name,bio) VALUES($1||'@example.invalid',$1,'!',$1,$2) RETURNING id", name, fmt.Sprintf("old-profile-%d", i)).Scan(id); err != nil {
			t.Fatal(err)
		}
	}
	// Generate deterministic, incompressible synthetic posts; the archive must
	// span more than one chunk so the rollback proves more than a metadata edit.
	rng := rand.New(rand.NewSource(42))
	var posts []string
	for range 180 {
		buf := make([]byte, 1024)
		if _, err := rng.Read(buf); err != nil {
			t.Fatal(err)
		}
		posts = append(posts, hex.EncodeToString(buf))
	}
	exec("INSERT INTO posts(user_id,content,visibility) SELECT $1,p,'private' FROM unnest($2::text[]) p", a, posts)
	s := &server{db: db}
	queue := func(user int64) int64 {
		t.Helper()
		var id int64
		if err := db.QueryRow(ctx, "INSERT INTO account_data_exports(user_id) VALUES($1) RETURNING id", user).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	process := func() {
		t.Helper()
		if worked, err := s.processOneDataExport(ctx, nil); err != nil || !worked {
			t.Fatal("export worker", worked, err)
		}
	}
	type archiveState struct {
		status   string
		attempts int
		size     int64
		contents []byte
		chunks   int
	}
	read := func(id int64) archiveState {
		t.Helper()
		var state archiveState
		if err := db.QueryRow(ctx, "SELECT status,attempts,size_bytes FROM account_data_exports WHERE id=$1", id).Scan(&state.status, &state.attempts, &state.size); err != nil {
			t.Fatal(err)
		}
		rows, err := db.Query(ctx, "SELECT part,content FROM account_data_export_chunks WHERE export_id=$1 ORDER BY part", id)
		if err != nil {
			t.Fatal(err)
		}
		defer rows.Close()
		for rows.Next() {
			var part int
			var content []byte
			if err := rows.Scan(&part, &content); err != nil || part != state.chunks || len(content) == 0 || len(content) > 65536 {
				t.Fatal("invalid chunk", part, err)
			}
			state.contents = append(state.contents, content...)
			state.chunks++
		}
		if err := rows.Err(); err != nil || state.size != int64(len(state.contents)) {
			t.Fatal("archive size mismatch", err)
		}
		return state
	}
	verify := func(state archiveState, uid int64, bio string, wantPosts []string) {
		t.Helper()
		if state.status != "ready" || state.attempts != 0 {
			t.Fatal("archive not ready")
		}
		z, err := zip.NewReader(bytes.NewReader(state.contents), int64(len(state.contents)))
		if err != nil {
			t.Fatal(err)
		}
		found := map[string]bool{}
		for _, f := range z.File {
			if f.Name != "profile.json" && f.Name != "posts.json" {
				continue
			}
			if found[f.Name] {
				t.Fatal("duplicate archive entry")
			}
			found[f.Name] = true
			r, err := f.Open()
			if err != nil {
				t.Fatal(err)
			}
			raw, err := io.ReadAll(r)
			r.Close()
			if err != nil {
				t.Fatal(err)
			}
			if f.Name == "profile.json" {
				var v []struct {
					ID  int64
					Bio string
				}
				if err := json.Unmarshal(raw, &v); err != nil || len(v) != 1 || v[0].ID != uid || v[0].Bio != bio {
					t.Fatal("profile export mismatch", err)
				}
			} else {
				var v []struct{ Content string }
				if err := json.Unmarshal(raw, &v); err != nil || len(v) != len(wantPosts) {
					t.Fatal("post export count mismatch", len(v), err)
				}
				if len(wantPosts) > 0 {
					got := map[string]bool{}
					for _, p := range v {
						got[p.Content] = true
					}
					for _, p := range wantPosts {
						if !got[p] {
							t.Fatal("missing synthetic post")
						}
					}
				}
			}
		}
		if len(found) != 2 {
			t.Fatal("missing profile or posts archive entry")
		}
	}
	old, control := queue(a), queue(b)
	process()
	process()
	before, other := read(old), read(control)
	verify(before, a, "old-profile-0", posts)
	verify(other, b, "old-profile-1", nil)
	if before.chunks < 3 {
		t.Fatal("scale fixture did not span three chunks")
	}
	exec("UPDATE users SET bio='new-profile-0' WHERE id=$1", a)
	replacement := queue(a)
	exec("UPDATE account_data_exports SET attempts=2,available_at=NOW()+INTERVAL '10 minutes' WHERE id=$1", replacement)
	checkUnchanged := func(wantAttempt int) {
		t.Helper()
		new := read(replacement)
		if new.status != "queued" || new.attempts != wantAttempt || new.chunks != 0 || new.size != 0 {
			t.Fatal("partial replacement persisted")
		}
		for _, p := range []struct {
			id   int64
			want archiveState
		}{{old, before}, {control, other}} {
			got := read(p.id)
			if got.status != p.want.status || got.attempts != p.want.attempts || got.size != p.want.size || got.chunks != p.want.chunks || !bytes.Equal(got.contents, p.want.contents) {
				t.Fatal("ready archive changed during failed replacement")
			}
		}
	}
	if err = s.buildDataExport(ctx, nil, replacement, a, 1); err == nil || err.Error() != "export claim lost" {
		t.Fatal("stale worker was not rejected", err)
	}
	checkUnchanged(2)
	// Deferred failure executes at commit, after new archive chunks exist
	// and the old archive has been marked expired and its chunks deleted.
	exec("CREATE FUNCTION fixture_export_commit_fault() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture export commit fault'; END $$")
	exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER fixture_export_commit_fault AFTER UPDATE ON account_data_exports DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.id=%d AND NEW.status='ready') EXECUTE FUNCTION fixture_export_commit_fault()", replacement))
	if err = s.buildDataExport(ctx, nil, replacement, a, 2); err == nil || !strings.Contains(err.Error(), "fixture export commit fault") {
		t.Fatal("expected injected commit fault", err)
	}
	checkUnchanged(2)
	exec("DROP TRIGGER fixture_export_commit_fault ON account_data_exports")
	exec("DROP FUNCTION fixture_export_commit_fault()")
	exec("UPDATE account_data_exports SET available_at=NOW() WHERE id=$1", replacement)
	process()
	final := read(replacement)
	verify(final, a, "new-profile-0", posts)
	if final.chunks < 3 || bytes.Equal(final.contents, before.contents) {
		t.Fatal("replacement archive missing or unchanged")
	}
	retired := read(old)
	if retired.status != "expired" || retired.chunks != 0 || retired.size != 0 {
		t.Fatal("old archive not retired")
	}
	remaining := read(control)
	if remaining.status != "ready" || !bytes.Equal(remaining.contents, other.contents) {
		t.Fatal("unrelated archive changed")
	}
	if worked, err := s.processOneDataExport(ctx, nil); err != nil || worked {
		t.Fatal("duplicate queue claim", worked, err)
	}
	// Hold only the owned posts table until the export has read the profile
	// and demonstrably reached the blocked posts query. Commit both edits
	// together; a read-committed export would mix the two data versions.
	snapshotID := queue(a)
	hold, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	workerCtx, stopWorker := context.WithTimeout(ctx, 15*time.Second)
	type outcome struct {
		worked bool
		err    error
	}
	workerDone := make(chan outcome, 1)
	started, finished := false, false
	defer func() {
		_ = hold.Rollback(context.Background())
		stopWorker()
		if started && !finished {
			select {
			case <-workerDone:
			case <-time.After(3 * time.Second):
				t.Error("export worker did not stop after cancellation")
			}
		}
	}()
	var holderPID int32
	if err = hold.QueryRow(ctx, "SELECT pg_backend_pid()").Scan(&holderPID); err != nil {
		t.Fatal(err)
	}
	if _, err = hold.Exec(ctx, "LOCK TABLE posts IN ACCESS EXCLUSIVE MODE"); err != nil {
		t.Fatal(err)
	}
	started = true
	go func() { worked, err := s.processOneDataExport(workerCtx, nil); workerDone <- outcome{worked, err} }()
	observe, stopObserve := context.WithTimeout(ctx, 10*time.Second)
	defer stopObserve()
	tick := time.NewTicker(10 * time.Millisecond)
	defer tick.Stop()
	for {
		var blocked bool
		if err = db.QueryRow(observe, "SELECT EXISTS(SELECT 1 FROM pg_stat_activity WHERE datname=current_database() AND $1::int=ANY(pg_blocking_pids(pid)) AND query LIKE '%FROM posts WHERE user_id%')", holderPID).Scan(&blocked); err != nil {
			t.Fatal("observe blocked export", err)
		}
		if blocked {
			break
		}
		select {
		case result := <-workerDone:
			finished = true
			t.Fatal("worker finished before snapshot reached locked posts", result.err)
		case <-observe.Done():
			t.Fatal("export never reached the locked posts query")
		case <-tick.C:
		}
	}
	const concurrentPost = "post-created-together-with-new-profile"
	if _, err = hold.Exec(ctx, "UPDATE users SET bio='concurrent-profile-0' WHERE id=$1", a); err != nil {
		t.Fatal(err)
	}
	if _, err = hold.Exec(ctx, "INSERT INTO posts(user_id,content,visibility) VALUES($1,$2,'private')", a, concurrentPost); err != nil {
		t.Fatal(err)
	}
	if err = hold.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	select {
	case result := <-workerDone:
		finished = true
		if result.err != nil || !result.worked {
			t.Fatal("snapshot export", result.worked, result.err)
		}
	case <-workerCtx.Done():
		t.Fatal("snapshot worker did not finish")
	}
	verify(read(snapshotID), a, "new-profile-0", posts)
	latestID := queue(a)
	process()
	verify(read(latestID), a, "concurrent-profile-0", append(append([]string(nil), posts...), concurrentPost))
	for _, id := range []int64{replacement, snapshotID} {
		if state := read(id); state.status != "expired" || state.chunks != 0 || state.size != 0 {
			t.Fatal("prior archive not retired")
		}
	}
	if state := read(control); state.status != "ready" || !bytes.Equal(state.contents, other.contents) {
		t.Fatal("unrelated archive changed during snapshot")
	}
	if worked, err := s.processOneDataExport(ctx, nil); err != nil || worked {
		t.Fatal("unexpected remaining work", worked, err)
	}
	t.Log("observed blocked posts query; earlier and subsequent snapshots each coherent")

}
