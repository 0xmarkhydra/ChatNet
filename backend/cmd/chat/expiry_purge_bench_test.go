package main

import (
	"context"
	"fmt"
	"os"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
)

type purgeWindowFixture struct {
	db           *pgxpool.Pool
	room, source int64
	users, ids   []int64
	prefix       string
}

func setupPurgeWindow(t testing.TB, db *pgxpool.Pool, n int) purgeWindowFixture {
	t.Helper()
	ctx := context.Background()
	f := purgeWindowFixture{db: db, prefix: fmt.Sprintf("purge_fixture_%d_", time.Now().UnixNano())}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range 3 {
		name := f.prefix + fmt.Sprint(i)
		var id int64
		if e := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&id); e != nil {
			t.Fatal(e)
		}
		f.users = append(f.users, id)
	}
	t.Cleanup(func() {
		if _, e := db.Exec(ctx, "DELETE FROM users WHERE id=ANY($1::bigint[])", f.users); e != nil {
			t.Error(e)
		}
	})
	if e := db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','purge fixture',$1) RETURNING id", f.users[0]).Scan(&f.room); e != nil {
		t.Fatal(e)
	}
	t.Cleanup(func() {
		if _, e := db.Exec(ctx, "DELETE FROM expired_message_media WHERE left(storage_ref,length($1))=$1", f.prefix); e != nil {
			t.Error(e)
		}
		if _, e := db.Exec(ctx, "DELETE FROM conversations WHERE id=$1", f.room); e != nil {
			t.Error(e)
		}
	})
	exec(`INSERT INTO conversation_members(conversation_id,user_id,role) SELECT $1,u,CASE WHEN u=$2 THEN 'owner' ELSE 'member' END FROM unnest($3::bigint[]) u`, f.room, f.users[0], f.users)
	if e := db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'ordinary retained') RETURNING id", f.room, f.users[0]).Scan(&f.source); e != nil {
		t.Fatal(e)
	}
	rows, e := db.Query(ctx, `INSERT INTO messages(conversation_id,user_id,text,client_id,request_fingerprint,expires_at,reply_to_message_id,reply_to_story_id,kind)
 SELECT $1,CASE WHEN i%2=0 THEN $3::bigint ELSE $2::bigint END,'secret fixture '||i,$4||i,repeat('a',64),NOW()+INTERVAL '1 day',$5,1,'live_location'
 FROM generate_series(1,$6::int) i ORDER BY i RETURNING id`, f.room, f.users[0], f.users[1], f.prefix, f.source, n)
	if e != nil {
		t.Fatal(e)
	}
	for rows.Next() {
		var id int64
		if e = rows.Scan(&id); e != nil {
			rows.Close()
			t.Fatal(e)
		}
		f.ids = append(f.ids, id)
	}
	rows.Close()
	if e = rows.Err(); e != nil || len(f.ids) != n {
		t.Fatalf("messages %d %v", len(f.ids), e)
	}
	exec(`INSERT INTO message_reports(reporter_id,reported_user_id,conversation_id,target_id,reason,snapshot)
 SELECT $1,user_id,conversation_id,id,'fixture report',text FROM messages WHERE id=ANY($2::bigint[])`, f.users[2], f.ids)
	// A different non-expiring message still references the shared media.
	exec(`INSERT INTO message_attachments(message_id,storage_ref,original_name,content_type,size_bytes,kind) VALUES($1,$2,'retained','application/pdf',1,'file')`, f.source, f.prefix+"shared")
	return f
}

func (f purgeWindowFixture) prepare(t testing.TB, n int) {
	t.Helper()
	ctx := context.Background()
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := f.db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for _, table := range []string{"message_pins", "message_attachments", "message_translations", "message_reactions", "message_structured_data"} {
		exec("DELETE FROM "+table+" WHERE message_id=ANY($1::bigint[])", f.ids)
	}
	exec("DELETE FROM expired_message_media WHERE left(storage_ref,length($1))=$1", f.prefix)
	exec(`INSERT INTO expired_message_media(storage_ref,owner_id,state) VALUES
 ($1||'shared',$2,'shared'),($1||'pending',$2,'pending'),($1||'deleted',$2,'deleted'),($1||'unowned',$2,'unowned')`, f.prefix, f.users[2])
	// Reverse the time order relative to IDs and preserve some existing deletion timestamps.
	exec(`UPDATE messages m SET text='secret fixture '||v.ord,expires_at=CASE WHEN v.ord<=$2 THEN NOW()-make_interval(mins=>v.ord::int) ELSE NOW()+INTERVAL '1 day' END,
 expiry_purged_at=NULL,expiry_notified_at=NULL,edited_at=NOW(),deleted_at=CASE WHEN v.ord%5=0 THEN TIMESTAMPTZ '2025-01-01' END,reply_to_message_id=$3,reply_to_story_id=1,
 saved_source_id=CASE WHEN v.ord=1 THEN $3::bigint ELSE NULL END
 FROM unnest($1::bigint[]) WITH ORDINALITY v(id,ord) WHERE m.id=v.id`, f.ids, n, f.source)
	exec(`INSERT INTO message_attachments(message_id,storage_ref,original_name,content_type,size_bytes,kind,position)
 SELECT id,ref,'fixture','application/pdf',1,'file',pos::int
 FROM unnest($1::bigint[]) id CROSS JOIN LATERAL unnest(ARRAY[$2||'new-'||id,$2||'common',$2||'shared',$2||'pending',$2||'deleted',$2||'unowned',$2||'common']) WITH ORDINALITY a(ref,pos)`, f.ids, f.prefix)
	exec("INSERT INTO message_pins(message_id,pinned_by) SELECT id,$2 FROM unnest($1::bigint[]) id", f.ids, f.users[0])
	exec("INSERT INTO message_translations(message_id,target_language,translated_text) SELECT id,'en','fixture translation' FROM unnest($1::bigint[]) id", f.ids)
	exec("INSERT INTO message_reactions(message_id,user_id,emoji) SELECT id,$2,'👍' FROM unnest($1::bigint[]) id", f.ids, f.users[2])
	exec(`INSERT INTO message_structured_data(message_id,payload) SELECT id,'{"fixture":1}' FROM unnest($1::bigint[]) id`, f.ids)
}

func (f purgeWindowFixture) verify(t testing.TB, n int) {
	t.Helper()
	ctx := context.Background()
	rows, e := f.db.Query(ctx, `SELECT id,text,client_id,request_fingerprint,expires_at<=NOW(),expiry_purged_at IS NOT NULL,expiry_notified_at IS NULL,
 deleted_at IS NOT NULL,deleted_at=TIMESTAMPTZ '2025-01-01',edited_at IS NULL,reply_to_message_id IS NULL,reply_to_story_id IS NULL,saved_source_id IS NULL
 FROM messages WHERE id=ANY($1::bigint[]) ORDER BY id`, f.ids)
	if e != nil {
		t.Fatal(e)
	}
	i := 0
	for rows.Next() {
		var id int64
		var text, client, fp string
		var due, purged, notNotified, deleted, editNull, replyNull, storyNull, sourceNull bool
		var oldDeleted *bool
		if e = rows.Scan(&id, &text, &client, &fp, &due, &purged, &notNotified, &deleted, &oldDeleted, &editNull, &replyNull, &storyNull, &sourceNull); e != nil {
			rows.Close()
			t.Fatal(e)
		}
		if i >= len(f.ids) || id != f.ids[i] || client != f.prefix+fmt.Sprint(i+1) || fp != strings.Repeat("a", 64) || !notNotified {
			rows.Close()
			t.Fatalf("immutable fields changed %d", i)
		}
		active := i < n
		if purged != active || due != active || editNull != active || replyNull != active || storyNull != active || sourceNull != (active || i != 0) || deleted != (active || (i+1)%5 == 0) || ((i+1)%5 == 0 && (oldDeleted == nil || !*oldDeleted)) || active && text != "" || !active && text != fmt.Sprintf("secret fixture %d", i+1) {
			rows.Close()
			t.Fatalf("scrub state %d due=%v purged=%v text=%q", i, due, purged, text)
		}
		i++
	}
	rows.Close()
	if e = rows.Err(); e != nil || i != len(f.ids) {
		t.Fatalf("rows %d %v", i, e)
	}
	for _, table := range []string{"message_pins", "message_attachments", "message_translations", "message_reactions", "message_structured_data"} {
		var nGone, nRemain int
		if e = f.db.QueryRow(ctx, "SELECT (SELECT count(*) FROM "+table+" WHERE message_id=ANY($1::bigint[])),(SELECT count(*) FROM "+table+" WHERE message_id=ANY($2::bigint[]))", f.ids[:n], f.ids[n:]).Scan(&nGone, &nRemain); e != nil {
			t.Fatal(e)
		}
		mult := 1
		if table == "message_attachments" {
			mult = 7
		}
		if nGone != 0 || nRemain != (len(f.ids)-n)*mult {
			t.Fatalf("%s gone=%d remain=%d", table, nGone, nRemain)
		}
	}
	var reports, retained int
	if e = f.db.QueryRow(ctx, "SELECT (SELECT count(*) FROM message_reports WHERE target_id=ANY($1::bigint[]) AND snapshot LIKE 'secret fixture %'),(SELECT count(*) FROM message_attachments WHERE message_id=$2)", f.ids, f.source).Scan(&reports, &retained); e != nil || reports != len(f.ids) || retained != 1 {
		t.Fatalf("report/retained %d %d %v", reports, retained, e)
	}
	type mediaState struct {
		owner int64
		state string
	}
	expected := map[string]mediaState{"shared": {f.users[2], "shared"}, "pending": {f.users[2], "pending"}, "deleted": {f.users[2], "deleted"}, "unowned": {f.users[2], "unowned"}}
	if n > 0 {
		firstOwner := f.users[(n-1)%2]
		expected["common"] = mediaState{firstOwner, "pending"}
		expected["shared"] = mediaState{firstOwner, "pending"}
		for i, id := range f.ids[:n] {
			expected[fmt.Sprintf("new-%d", id)] = mediaState{f.users[i%2], "pending"}
		}
	}
	rows, e = f.db.Query(ctx, "SELECT storage_ref,owner_id,state FROM expired_message_media WHERE left(storage_ref,length($1))=$1", f.prefix)
	if e != nil {
		t.Fatal(e)
	}
	for rows.Next() {
		var ref, state string
		var owner int64
		if e = rows.Scan(&ref, &owner, &state); e != nil {
			rows.Close()
			t.Fatal(e)
		}
		k := strings.TrimPrefix(ref, f.prefix)
		want, ok := expected[k]
		if !ok || want != (mediaState{owner, state}) {
			rows.Close()
			t.Fatalf("queue %s got %d/%s want %+v", k, owner, state, want)
		}
		delete(expected, k)
	}
	rows.Close()
	if e = rows.Err(); e != nil || len(expected) != 0 {
		t.Fatalf("queue missing %v err %v", expected, e)
	}
}

func purgeWindow(s *server, ctx context.Context, n int) (int, error) {
	return s.purgeExpiredMessages(ctx, 32)
}

func TestPurgeWindowParityIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
	}
	ctx := context.Background()
	cfg, e := pgxpool.ParseConfig(dsn)
	if e != nil {
		t.Fatal(e)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") {
		t.Fatal("disposable database required")
	}
	db, e := pgxpool.NewWithConfig(ctx, cfg)
	if e != nil {
		t.Fatal(e)
	}
	t.Cleanup(db.Close)
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	f := setupPurgeWindow(t, db, 34)
	s := &server{db: db}
	for _, n := range []int{1, 16, 32} {
		f.prepare(t, n)
		if count, e := purgeWindow(s, ctx, n); e != nil || count != n {
			t.Fatalf("purge %d/%d: %v", count, n, e)
		}
		f.verify(t, n)
		if count, e := purgeWindow(s, ctx, 32); e != nil || count != 0 {
			t.Fatalf("purged future or terminal messages: %d %v", count, e)
		}
	}
}

func BenchmarkPurgeWindow(b *testing.B) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		b.Skip("isolated PostgreSQL required")
	}
	ctx := context.Background()
	cfg, e := pgxpool.ParseConfig(dsn)
	if e != nil {
		b.Fatal(e)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") {
		b.Fatal("disposable database required")
	}
	trace := &conversationQueryTrace{}
	cfg.ConnConfig.Tracer = trace
	db, e := pgxpool.NewWithConfig(ctx, cfg)
	if e != nil {
		b.Fatal(e)
	}
	b.Cleanup(db.Close)
	if e = database.Migrate(ctx, db); e != nil {
		b.Fatal(e)
	}
	s := &server{db: db}
	for _, n := range []int{1, 16, 32} {
		b.Run(fmt.Sprint(n), func(b *testing.B) {
			f := setupPurgeWindow(b, db, 34)
			lat := make([]int64, b.N)
			var queries int64
			b.ReportAllocs()
			b.ResetTimer()
			for i := range lat {
				b.StopTimer()
				f.prepare(b, n)
				trace.queries.Store(0)
				b.StartTimer()
				start := time.Now()
				count, e := purgeWindow(s, ctx, n)
				lat[i] = time.Since(start).Nanoseconds()
				b.StopTimer()
				queries += trace.queries.Load()
				if e != nil || count != n {
					b.Fatalf("purge %d/%d: %v", count, n, e)
				}
				f.verify(b, n)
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
}

func TestPurgeWindowRollbackAndConcurrencyIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	t.Cleanup(cancel)
	cfg, e := pgxpool.ParseConfig(dsn)
	if e != nil {
		t.Fatal(e)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") {
		t.Fatal("disposable database required")
	}
	db, e := pgxpool.NewWithConfig(ctx, cfg)
	if e != nil {
		t.Fatal(e)
	}
	t.Cleanup(db.Close)
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	f := setupPurgeWindow(t, db, 34)
	s := &server{db: db}
	f.prepare(t, 32)
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	allIDs := append(append([]int64(nil), f.ids...), f.source)
	snapshot := func() []string {
		t.Helper()
		var result []string
		read := func(table, predicate string, arg any) {
			t.Helper()
			var rows string
			if e := db.QueryRow(ctx, "SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY to_jsonb(x)::text),'[]'::jsonb)::text FROM "+table+" x WHERE "+predicate, arg).Scan(&rows); e != nil {
				t.Fatal(e)
			}
			result = append(result, rows)
		}
		read("conversations", "id=$1", f.room)
		read("conversation_members", "conversation_id=$1", f.room)
		read("messages", "id=ANY($1::bigint[])", allIDs)
		for _, table := range []string{"message_pins", "message_attachments", "message_translations", "message_reactions", "message_structured_data"} {
			read(table, "message_id=ANY($1::bigint[])", allIDs)
		}
		read("message_reports", "target_id=ANY($1::bigint[])", allIDs)
		read("expired_message_media", "left(storage_ref,length($1))=$1", f.prefix)
		return result
	}
	withCommitFault := func(id int64, check func()) {
		t.Helper()
		ident := fmt.Sprintf("purge_fixture_commit_%d", f.room)
		exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture purge commit failure'; END $$")
		defer func() {
			if _, e := db.Exec(context.Background(), "DROP FUNCTION "+ident+"()"); e != nil {
				t.Error(e)
			}
		}()
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER UPDATE ON messages DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (OLD.id=%d AND NEW.expiry_purged_at IS NOT NULL) EXECUTE FUNCTION %s()", ident, id, ident))
		defer func() {
			if _, e := db.Exec(context.Background(), "DROP TRIGGER "+ident+" ON messages"); e != nil {
				t.Error(e)
			}
		}()
		check()
	}
	checkUnchanged := func(before []string) {
		t.Helper()
		if !slices.Equal(snapshot(), before) {
			t.Fatal("commit failure changed message, child, report, or media queue state")
		}
	}
	// A deferred failure occurs after all batch statements finish. A nonzero
	// count means the worker must not retry the uncertain commit per message.
	beforeCommit := snapshot()
	withCommitFault(f.ids[30], func() {
		if n, e := s.purgeExpiredMessages(ctx, 32); n != 32 || e == nil || !strings.Contains(e.Error(), "fixture purge commit failure") {
			t.Fatalf("batch commit result %d %v", n, e)
		}
		checkUnchanged(beforeCommit)
		s.purgeExpiryWindow(ctx)
		checkUnchanged(beforeCommit) // Fallback would scrub the oldest predecessor.
	})
	if t.Failed() {
		return
	}
	var rejected = f.ids[30] // second-oldest by expiry
	exec(`CREATE FUNCTION purge_fixture_reject() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture purge failure'; END $$`)
	t.Cleanup(func() {
		if _, e := db.Exec(context.Background(), "DROP FUNCTION purge_fixture_reject() CASCADE"); e != nil {
			t.Error(e)
		}
	})
	exec(fmt.Sprintf(`CREATE TRIGGER purge_fixture_reject BEFORE UPDATE ON messages FOR EACH ROW WHEN (OLD.id=%d AND NEW.expiry_purged_at IS NOT NULL) EXECUTE FUNCTION purge_fixture_reject()`, rejected))
	if n, e := s.purgeExpiredMessages(ctx, 32); n != 0 || e == nil {
		t.Fatalf("batch should roll back %d %v", n, e)
	}
	var marked, children, queued int
	if e = db.QueryRow(ctx, `SELECT (SELECT count(*) FROM messages WHERE id=ANY($1::bigint[]) AND expiry_purged_at IS NOT NULL),
 (SELECT count(*) FROM message_attachments WHERE message_id=ANY($1::bigint[])),
 (SELECT count(*) FROM expired_message_media WHERE left(storage_ref,length($2))=$2)`, f.ids, f.prefix).Scan(&marked, &children, &queued); e != nil || marked != 0 || children != len(f.ids)*7 || queued != 4 {
		t.Fatalf("partial rollback marked=%d children=%d queued=%d %v", marked, children, queued, e)
	}
	s.purgeExpiryWindow(ctx)
	var scrubbed int64
	if e = db.QueryRow(ctx, "SELECT id FROM messages WHERE id=ANY($1::bigint[]) AND expiry_purged_at IS NOT NULL", f.ids).Scan(&scrubbed); e != nil || scrubbed != f.ids[31] {
		t.Fatalf("fallback did not preserve oldest predecessor: %d %v", scrubbed, e)
	}
	if e = db.QueryRow(ctx, "SELECT count(*) FROM messages WHERE id=ANY($1::bigint[]) AND expiry_purged_at IS NOT NULL", f.ids).Scan(&marked); e != nil || marked != 1 {
		t.Fatalf("unexpected fallback count %d %v", marked, e)
	}
	exec("DROP TRIGGER purge_fixture_reject ON messages")
	// Overlapping expiration windows, disjoint SKIP LOCKED claims, shared refs.
	type result struct {
		n   int
		err error
	}
	start := make(chan struct{})
	done := make(chan result, 2)
	for range 2 {
		go func() { <-start; n, e := s.purgeExpiredMessages(ctx, 16); done <- result{n, e} }()
	}
	close(start)
	total := 0
	for range 2 {
		r := <-done
		if r.err != nil {
			t.Fatal(r.err)
		}
		total += r.n
	}
	if total != 31 {
		t.Fatalf("remaining count %d", total)
	}
	f.verify(t, 32)
	// A worker window is capped at 32; 34 due rows require a second tick.
	f.prepare(t, 34)
	s.purgeExpiryWindow(ctx)
	if e = db.QueryRow(ctx, "SELECT count(*) FROM messages WHERE id=ANY($1::bigint[]) AND expiry_purged_at IS NOT NULL", f.ids).Scan(&marked); e != nil || marked != 32 {
		t.Fatalf("worker limit %d %v", marked, e)
	}
	s.purgeExpiryWindow(ctx)
	f.verify(t, 34)
	// No-expiry and terminal messages must remain outside the selection.
	exec("UPDATE messages SET expires_at=NULL WHERE id=$1", f.source)
	if n, e := s.purgeExpiredMessages(ctx, 32); n != 0 || e != nil {
		t.Fatalf("unexpected work %d %v", n, e)
	}
	// The single-row fast path and the individual fallback have the same
	// commit boundary; a later tick may retry only after the failure clears.
	f.prepare(t, 1)
	beforeCommit = snapshot()
	withCommitFault(f.ids[0], func() {
		if n, e := s.purgeExpiredMessages(ctx, 32); n != 1 || e == nil || !strings.Contains(e.Error(), "fixture purge commit failure") {
			t.Fatalf("single-row commit result %d %v", n, e)
		}
		checkUnchanged(beforeCommit)
		if done, e := s.purgeOneExpiredMessage(ctx); !done || e == nil || !strings.Contains(e.Error(), "fixture purge commit failure") {
			t.Fatalf("individual commit result %v %v", done, e)
		}
		checkUnchanged(beforeCommit)
		s.purgeExpiryWindow(ctx)
		checkUnchanged(beforeCommit)
	})
	if t.Failed() {
		return
	}
	s.purgeExpiryWindow(ctx)
	f.verify(t, 1)
	if n, e := s.purgeExpiredMessages(ctx, 32); n != 0 || e != nil {
		t.Fatalf("unexpected work after single-row retry %d %v", n, e)
	}

}
