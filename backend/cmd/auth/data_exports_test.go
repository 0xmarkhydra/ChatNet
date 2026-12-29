package main

import (
	"archive/zip"
	"bytes"
	"context"
	"crypto/rand"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/mailer"
	"chatnet/internal/objectstore"
	"chatnet/internal/ratelimit"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"golang.org/x/crypto/bcrypt"
)

func TestExpandedDataExportPrivacyIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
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
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	var ids [2]int64
	var trip [2]string
	var refs, journalRefs [2]string
	// Cascading user deletion queues each fixture document for cleanup.
	// Remove only those jobs after the deferred user deletions have run.
	defer func() {
		if _, err := db.Exec(context.Background(), `DELETE FROM travel_document_file_cleanup WHERE storage_ref<>'' AND storage_ref=ANY($1::text[])`, refs[:]); err != nil {
			t.Errorf("cleanup fixture document jobs: %v", err)
		}
	}()
	marks := [2]string{"owner-zero-fixture", "owner-one-fixture"}
	// Runs after the user deletes below, whose cascade queues each document file.
	defer db.Exec(context.Background(), "DELETE FROM travel_document_file_cleanup WHERE creator_id=ANY($1::bigint[])", ids[:])
	for i := range ids {
		name := fmt.Sprintf("expanded_export_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name,bio) VALUES($1,$2,'!',$2,$3) RETURNING id", name+"@example.invalid", name, marks[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		trip[i] = uuid.NewString()
		exec("INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2::uuid,$3,$3,'2026-12-24','2026-12-27')", ids[i], trip[i], marks[i])
		refs[i] = fmt.Sprintf("s3://fixture/chatnet/travel-document/%d/ticket.pdf", ids[i])
		journalRefs[i] = fmt.Sprintf("s3://fixture/chatnet/feed/%d/journal.jpg", ids[i])
	}
	defer db.Exec(context.Background(), "DELETE FROM market_orders WHERE buyer_id=ANY($1::bigint[]) OR seller_id=ANY($1::bigint[])", ids[:])
	exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES($1,$2,$1,'accepted')", ids[0], ids[1])
	favorites := []string{"sovi-hi", "cat-01-curious"}
	for i, id := range ids {
		exec("INSERT INTO user_sticker_favorites(user_id,sticker_id) SELECT $1,id FROM stickers WHERE slug=$2", id, favorites[i])
		exec(`INSERT INTO travel_passport_settings(user_id,visibility,pinned_badge,appearance_json)
			VALUES($1,'private',$2,jsonb_build_object('tagline',$2::text))`, id, marks[i])
		var post, order int64
		if err = db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility) VALUES($1,$2,'private') RETURNING id", id, marks[i]).Scan(&post); err != nil {
			t.Fatal(err)
		}
		exec("INSERT INTO comments(user_id,post_id,content) VALUES($1,$2,$3)", id, post, marks[i])
		exec("INSERT INTO stories(user_id,kind,text_content,text_background) VALUES($1,'text',$2,'berry')", id, marks[i])
		exec("INSERT INTO travel_packing_items(trip_owner_id,trip_id,user_id,id,name,position) VALUES($1,$2::uuid,$3,$4::uuid,$5,0)", ids[0], trip[0], id, uuid.NewString(), marks[i])
		exec(`INSERT INTO travel_documents(user_id,trip_id,id,creator_id,kind,name,booking_code,storage_ref,file_name,content_type,size_bytes)
 VALUES($1,$2::uuid,$3::uuid,$4,'ticket',$5,'secret-booking-fixture',$6,$5||'.pdf','application/pdf',10)`, ids[0], trip[0], uuid.NewString(), id, marks[i], refs[i])
		photos, _ := json.Marshal([]map[string]string{{"storageRef": journalRefs[i], "name": marks[i] + ".jpg"}, {"storageRef": journalRefs[1-i], "name": "foreign.jpg"}})
		exec("INSERT INTO travel_journal_notes(user_id,id,day,note,title,trip_owner_id,trip_id,photos) VALUES($1,$2::uuid,'2026-12-24',$3,$3,$1,$4::uuid,$5::jsonb)", id, uuid.NewString(), marks[i], trip[i], photos)
		exec("INSERT INTO trusted_contacts(owner_id,contact_id,friend_low,friend_high,requested_safety,requested_location) VALUES($1,$2,$3,$4,TRUE,FALSE)", id, ids[1-i], ids[0], ids[1])
		exec("INSERT INTO saved_places(user_id,place_id) VALUES($1,$2)", id, []string{"vn-01", "vn-04"}[i])
		exec("INSERT INTO saved_custom_places(user_id,place_key,name,address,note,lat,lng) VALUES($1,$2,$2,$2,$2,10.5,20.5)", id, marks[i])
		exec("INSERT INTO market_products(seller_id,title,description,price_amount,price_unit,stock,status) VALUES($1,$2::text,$2::text,100,'VND',3,'published')", id, marks[i])
		if err = db.QueryRow(ctx, "INSERT INTO market_orders(buyer_id,seller_id,idempotency_key,amount_total,price_unit,status) VALUES($1,$2,$3,100,'VND','received') RETURNING id", id, ids[1-i], marks[i]).Scan(&order); err != nil {
			t.Fatal(err)
		}
		exec("INSERT INTO market_order_reviews(order_id,rating,comment) VALUES($1,5,$2)", order, marks[i])
		exec("INSERT INTO place_reviews(place_id,user_id,rating,comment) VALUES('vn-01',$1,5,$2)", id, marks[i])
		var event int64
		if err = db.QueryRow(ctx, "INSERT INTO social_events(creator_id,title,description,location,starts_at) VALUES($1,$2,$2,$2,NOW()+INTERVAL '1 day') RETURNING id", id, marks[i]).Scan(&event); err != nil {
			t.Fatal(err)
		}
		exec("INSERT INTO social_event_rsvps(event_id,user_id,status) VALUES($1,$2,'going')", event, id)
		exec("INSERT INTO user_follows(follower_id,followed_id) VALUES($1,$2)", id, ids[1-i])
		exec("INSERT INTO translation_history(user_id,id,source_text,target_language,translated_text) VALUES($1,$2::uuid,$3,'en',$3)", id, uuid.NewString(), marks[i])
		exec("INSERT INTO translation_history_settings(user_id,enabled) VALUES($1,TRUE)", id)
		exec("INSERT INTO account_security_events(user_id,kind,browser,device_type,network_hint) VALUES($1,'login',$2,'fixture','192.0.2.0/24')", id, marks[i])
		exec("INSERT INTO travel_trip_stages(user_id,trip_id,id,day,note,place_id,position,updated_by) VALUES($1,$2::uuid,$3::uuid,'2026-12-24',$4,'vn-01',0,$1)", id, trip[i], uuid.NewString(), marks[i])
	}
	// A shared trip stage last edited by the other account must not export that note or place.
	exec("INSERT INTO travel_trip_stages(user_id,trip_id,id,day,note,place_id,position,updated_by) VALUES($1,$2::uuid,$3::uuid,'2026-12-25',$4,'vn-04',1,$5)", ids[0], trip[0], uuid.NewString(), marks[1]+"-private-stage", ids[1])
	exec("INSERT INTO travel_trip_stages(user_id,trip_id,id,day,note,place_id,position,updated_at) VALUES($1,$2::uuid,$3::uuid,'2026-12-26',$4,'vn-04',2,NOW())", ids[0], trip[0], uuid.NewString(), marks[1]+"-deleted-editor-stage")
	object := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		for i, id := range ids {
			if r.Method == "GET" && (strings.HasSuffix(r.URL.Path, fmt.Sprintf("/travel-document/%d/ticket.pdf", id)) || strings.HasSuffix(r.URL.Path, fmt.Sprintf("/feed/%d/journal.jpg", id))) {
				w.Write([]byte(marks[i] + "-file"))
				return
			}
		}
		t.Error("unexpected object fetch", r.URL.Path)
		w.WriteHeader(404)
	}))
	defer object.Close()
	for key, val := range map[string]string{"S3_ENDPOINT": object.URL, "S3_BUCKET": "fixture", "S3_REGION": "us-east-1", "S3_ACCESS_KEY_ID": "fixture", "S3_SECRET_ACCESS_KEY": "fixture", "S3_FORCE_PATH_STYLE": "true"} {
		t.Setenv(key, val)
	}
	store := objectstore.NewFromEnv()
	s := &server{db: db, redis: rdb}
	for i, id := range ids {
		var exportID int64
		if err = db.QueryRow(ctx, "INSERT INTO account_data_exports(user_id) VALUES($1) RETURNING id", id).Scan(&exportID); err != nil {
			t.Fatal(err)
		}
		if ok, e := s.processOneDataExport(ctx, store); e != nil || !ok {
			t.Fatal("export", ok, e)
		}
		rows, e := db.Query(ctx, "SELECT content FROM account_data_export_chunks WHERE export_id=$1 ORDER BY part", exportID)
		if e != nil {
			t.Fatal(e)
		}
		var raw []byte
		for rows.Next() {
			var chunk []byte
			if e = rows.Scan(&chunk); e != nil {
				rows.Close()
				t.Fatal(e)
			}
			raw = append(raw, chunk...)
		}
		e = rows.Err()
		rows.Close()
		if e != nil {
			t.Fatal(e)
		}
		z, e := zip.NewReader(bytes.NewReader(raw), int64(len(raw)))
		if e != nil {
			t.Fatal(e)
		}
		seen := map[string]bool{}
		for _, f := range z.File {
			reader, e := f.Open()
			if e != nil {
				t.Fatal(e)
			}
			b, e := io.ReadAll(reader)
			reader.Close()
			if e != nil {
				t.Fatal(e)
			}
			seen[f.Name] = true
			if bytes.Contains(b, []byte(marks[1-i])) || bytes.Contains(b, []byte("secret-booking-fixture")) || bytes.Contains(b, []byte("s3://")) {
				t.Fatalf("foreign or secret data in %s", f.Name)
			}
			switch f.Name {
			case "travel_passport_settings.json":
				var settings []struct {
					Visibility string
					Badge      string `json:"pinned_badge"`
					Appearance struct{ Tagline string }
				}
				if err := json.Unmarshal(b, &settings); err != nil || len(settings) != 1 ||
					settings[0].Visibility != "private" || settings[0].Badge != marks[i] || settings[0].Appearance.Tagline != marks[i] {
					t.Fatal("missing or foreign passport preferences", err)
				}
			case "sticker_favorites.json":
				var rows []struct{ Slug string }
				if err := json.Unmarshal(b, &rows); err != nil || len(rows) != 1 || rows[0].Slug != favorites[i] {
					t.Fatal("expected only the owner's favorite sticker", rows, err)
				}
			case "comments.json", "stories.json", "trip_packing.json", "trip_documents.json", "saved_custom_places.json", "market_products.json", "market_reviews.json", "place_reviews.json", "events.json", "translation_history.json", "security_history.json", "trip_stages.json":
				if !bytes.Contains(b, []byte(marks[i])) {
					t.Fatalf("own data absent in %s", f.Name)
				}
			case "travel_journal.json":
				var notes []struct {
					Title       string `json:"title"`
					TripID      string `json:"trip_id"`
					TripOwnerID int64  `json:"trip_owner_id"`
				}
				if e = json.Unmarshal(b, &notes); e != nil || len(notes) != 1 || notes[0].Title != marks[i] || notes[0].TripID != trip[i] || notes[0].TripOwnerID != id {
					t.Fatal("journal title or trip absent", notes, e)
				}
			case "files.json":
				if !bytes.Contains(b, []byte(marks[i]+".jpg")) || bytes.Contains(b, []byte("foreign.jpg")) {
					t.Fatal("wrong journal photo manifest")
				}
			case "trusted_contacts.json", "saved_places.json", "event_rsvps.json", "follows.json", "translation_history_settings.json":
				var v []map[string]any
				if e = json.Unmarshal(b, &v); e != nil || len(v) == 0 {
					t.Fatal("own section empty", f.Name, e)
				}
			}
			if f.Name == "trip_stages.json" && i == 0 && bytes.Contains(b, []byte("vn-04")) {
				t.Fatal("foreign stage location leaked")
			}
			if strings.HasPrefix(f.Name, "files/") && !bytes.Equal(b, []byte(marks[i]+"-file")) {
				t.Fatal("foreign or wrong packed file")
			}
		}
		for _, q := range exportJSONQueries {
			if !seen[q.name+".json"] {
				t.Fatal("missing section", q.name)
			}
		}
		if !seen["files/00000001"] || !seen["files/00000002"] || seen["files/00000003"] {
			t.Fatal("incorrect packed document or journal photo count", seen)
		}
	}
}

func TestAccountDataExportIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	for range 2 {
		if err = database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	const pw = "fixture-export-password"
	hash, err := bcrypt.GenerateFromPassword([]byte(pw), bcrypt.MinCost)
	if err != nil {
		t.Fatal(err)
	}
	var ids [2]int64
	var tokens [2]string
	var sessionKeys []string
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		if len(sessionKeys) == 0 {
			return
		}
		if err := rdb.Del(cleanup, sessionKeys...).Err(); err != nil {
			t.Error(err)
			return
		}
		if n, err := rdb.Exists(cleanup, sessionKeys...).Result(); err != nil || n != 0 {
			t.Error("export fixture session keys remain", err)
		}
	}()
	exec := func(q string, a ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, a...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("export_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name,bio) VALUES($1,$2,$3,$2,$4) RETURNING id", name+"@example.invalid", name, string(hash), fmt.Sprintf("profile-fixture-%d", i)).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		var sid string
		if err = db.QueryRow(ctx, "INSERT INTO auth_sessions(token_hash,user_id,expires_at) VALUES($1,$2,NOW()+INTERVAL '1 hour') RETURNING session_id::text", name+"-private-session", ids[i]).Scan(&sid); err != nil {
			t.Fatal(err)
		}
		keys := []string{
			fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[i], sid),
			fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[i], sid),
		}
		if n, e := rdb.Exists(ctx, keys...).Result(); e != nil || n != 0 {
			t.Fatal("export fixture session keys occupied", e)
		}
		sessionKeys = append(sessionKeys, keys...)
		tokens[i], err = authx.Sign("export-test", ids[i], name, name, sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	stamp := uint64(time.Now().UnixNano())
	remote := fmt.Sprintf("[2001:db8:%x:%x:%x:%x::1]:1234", stamp>>48, stamp>>32&65535, stamp>>16&65535, stamp&65535)
	ip := clientIP(&http.Request{RemoteAddr: remote}, nil)
	rateKeys := func(start, end int64) []string {
		var keys []string
		for bucket := start; bucket <= end; bucket++ {
			keys = append(keys, fmt.Sprintf("chatnet:rate:data-export-ip:%d:%s", bucket, ip))
			for _, uid := range ids {
				for _, scope := range []string{"data-export-account", "data-export-status", "2fa-account"} {
					keys = append(keys, fmt.Sprintf("chatnet:rate:%s:%d:%d", scope, bucket, uid))
				}
			}
		}
		return keys
	}
	start := time.Now().Unix() / 600
	if n, err := rdb.Exists(ctx, rateKeys(start, start)...).Result(); err != nil || n != 0 {
		t.Fatal("export fixture rate keys occupied", err)
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		keys := rateKeys(start, time.Now().Unix()/600)
		if err := rdb.Del(cleanup, keys...).Err(); err != nil {
			t.Error(err)
			return
		}
		if n, err := rdb.Exists(cleanup, keys...).Result(); err != nil || n != 0 {
			t.Error("export fixture rate keys remain", err)
		}
	}()
	s := &server{db: db, redis: rdb, limiter: ratelimit.Limiter{Redis: rdb}, jwtSecret: "export-test", totpKey: bytes.Repeat([]byte{7}, 32)}
	plain, _, err := newTwoFactorSecret()
	if err != nil {
		t.Fatal(err)
	}
	encrypted, err := encryptTwoFactorSecret(s.totpKey, plain, ids[0])
	if err != nil {
		t.Fatal(err)
	}
	exec("INSERT INTO user_two_factor(user_id,secret_encrypted,enabled) VALUES($1,$2,TRUE)", ids[0], encrypted)
	var conv int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type) VALUES('direct') RETURNING id").Scan(&conv); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", conv)
	exec("INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'own-message-fixture'),($1,$3,'other-private-message')", conv, ids[0], ids[1])
	exec("INSERT INTO messages(conversation_id,user_id,text,saved_kind) VALUES($1,$2,'copied-private-note','note')", conv, ids[0])
	exec("INSERT INTO posts(user_id,content,visibility) VALUES($1,'own-post-fixture','private'),($2,'other-private-post','private')", ids[0], ids[1])
	ref := fmt.Sprintf("s3://fixture/chatnet/profile/%d/test.bin", ids[0])
	otherRef := fmt.Sprintf("s3://fixture/chatnet/profile/%d/foreign.bin", ids[1])
	exec("UPDATE users SET avatar_ref=$2,cover_ref=$3 WHERE id=$1", ids[0], ref, otherRef)
	file := make([]byte, 150000)
	if _, err = rand.Read(file); err != nil {
		t.Fatal(err)
	}
	var fileCalls int
	object := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != "GET" || !strings.HasSuffix(r.URL.Path, fmt.Sprintf("/profile/%d/test.bin", ids[0])) {
			t.Error("foreign or unexpected storage read")
			w.WriteHeader(404)
			return
		}
		fileCalls++
		w.Header().Set("Content-Length", fmt.Sprint(len(file)))
		w.Write(file)
	}))
	defer object.Close()
	t.Setenv("S3_ENDPOINT", object.URL)
	t.Setenv("S3_BUCKET", "fixture")
	t.Setenv("S3_REGION", "us-east-1")
	t.Setenv("S3_ACCESS_KEY_ID", "fixture")
	t.Setenv("S3_SECRET_ACCESS_KEY", "fixture")
	t.Setenv("S3_FORCE_PATH_STYLE", "true")
	store := objectstore.NewFromEnv()
	mux := http.NewServeMux()
	s.registerDataExports(mux)
	call := func(actor int, method, path, body string, code int) *httptest.ResponseRecorder {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.RemoteAddr = remote
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != code {
			t.Fatalf("%s %s: %d want %d %s", method, path, w.Code, code, w.Body.String())
		}
		return w
	}
	base := "/api/auth/data-exports"
	call(0, "POST", base, `{"password":"wrong"}`, 401)
	call(0, "POST", base, fmt.Sprintf(`{"password":%q}`, pw), 401)
	code := totpCode(plain, time.Now().Unix()/30, 6)
	req := fmt.Sprintf(`{"password":%q,"twoFactorCode":%q}`, pw, code)
	var created struct {
		ID     int64
		Status string
	}
	if err = json.Unmarshal(call(0, "POST", base, req, 202).Body.Bytes(), &created); err != nil || created.ID < 1 || created.Status != "queued" {
		t.Fatal(created, err)
	}
	path := fmt.Sprintf("%s/%d", base, created.ID)
	call(0, "POST", base, req, 429)
	call(1, "GET", path, "", 404)
	call(1, "POST", path+"/download", fmt.Sprintf(`{"password":%q}`, pw), 404)
	// Aborted archive must roll back all chunks; the original queue item remains.
	if worked, e := s.processOneDataExport(ctx, nil); e == nil || worked {
		t.Fatal("expected storage failure")
	}
	var n int
	var status string
	if err = db.QueryRow(ctx, "SELECT e.status,(SELECT count(*) FROM account_data_export_chunks WHERE export_id=e.id) FROM account_data_exports e WHERE id=$1", created.ID).Scan(&status, &n); err != nil || status != "queued" || n != 0 {
		t.Fatal(status, n, err)
	}
	exec("UPDATE account_data_exports SET available_at=NOW() WHERE id=$1", created.ID)
	if worked, e := s.processOneDataExport(ctx, store); e != nil || !worked {
		t.Fatal("restart", worked, e)
	}
	if fileCalls != 1 {
		t.Fatal("foreign or duplicate object read", fileCalls)
	}
	if err = db.QueryRow(ctx, "SELECT count(*) FROM account_data_export_chunks WHERE export_id=$1", created.ID).Scan(&n); err != nil || n < 3 {
		t.Fatal("archive not chunked", n, err)
	}
	// The session alone, or with only one of the two proofs, cannot download.
	download := path + "/download"
	call(0, "GET", download, "", 405)
	call(0, "POST", download, "{}", 400)
	call(0, "POST", download, `{"password":"wrong"}`, 401)
	call(0, "POST", download, fmt.Sprintf(`{"password":%q}`, pw), 401)
	// The code spent on the request cannot be reused for the download.
	call(0, "POST", download, req, 401)
	proof := func() string {
		t.Helper()
		exec("UPDATE user_two_factor SET last_totp_step=0 WHERE user_id=$1", ids[0])
		return fmt.Sprintf(`{"password":%q,"twoFactorCode":%q}`, pw, totpCode(plain, time.Now().Unix()/30, 6))
	}
	raw := call(0, "POST", download, proof(), 200).Body.Bytes()
	// Only accepted requests and downloads reach the owner's security history.
	var requested, downloaded int
	if err = db.QueryRow(ctx, "SELECT count(*) FILTER(WHERE kind='data_export_requested'),count(*) FILTER(WHERE kind='data_export_downloaded') FROM account_security_events WHERE user_id=ANY($1::bigint[])", ids[:]).Scan(&requested, &downloaded); err != nil || requested != 1 || downloaded != 1 {
		t.Fatal("security history", requested, downloaded, err)
	}
	zr, err := zip.NewReader(bytes.NewReader(raw), int64(len(raw)))
	if err != nil {
		t.Fatal(err)
	}
	seen := map[string]bool{}
	for _, f := range zr.File {
		if seen[f.Name] {
			t.Fatal("duplicate archive entry", f.Name)
		}
		seen[f.Name] = true
		r, e := f.Open()
		if e != nil {
			t.Fatal(e)
		}
		b, e := io.ReadAll(r)
		r.Close()
		if e != nil {
			t.Fatal(e)
		}
		if strings.HasPrefix(f.Name, "files/") {
			if !bytes.Equal(b, file) {
				t.Fatal("file differs")
			}
			continue
		}
		if !json.Valid(b) {
			t.Fatal("invalid json", f.Name)
		}
		for _, bad := range []string{"password_hash", "secret_encrypted", "token_hash", "recovery_hashes", "other-private-message", "other-private-post", "copied-private-note", "profile-fixture-1", "private-session", pw, string(hash), "s3://"} {
			if bytes.Contains(b, []byte(bad)) {
				t.Fatalf("private field in %s", f.Name)
			}
		}
		if f.Name == "messages.json" && !bytes.Contains(b, []byte("own-message-fixture")) {
			t.Fatal("own message missing")
		}
	}
	for _, q := range exportJSONQueries {
		if !seen[q.name+".json"] {
			t.Fatal("missing exported schema section", q.name)
		}
	}
	if !seen["files.json"] || !seen["files/00000001"] {
		t.Fatal("files missing")
	}
	var sent int
	mail := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		sent++
		raw, _ := io.ReadAll(r.Body)
		if bytes.Contains(raw, []byte("attachments")) || bytes.Contains(raw, []byte("private-session")) || r.Header.Get("Idempotency-Key") == "" {
			t.Error("unsafe export email")
		}
		w.WriteHeader(200)
	}))
	defer mail.Close()
	client, err := mailer.New("fixture", "fixture@example.invalid", mail.URL)
	if err != nil {
		t.Fatal(err)
	}
	for range 2 {
		if err = s.notifyDataExport(ctx, client); err != nil {
			t.Fatal(err)
		}
	}
	if sent != 1 {
		t.Fatal("duplicate notice", sent)
	}
	exec("UPDATE account_data_exports SET expires_at=NOW()-INTERVAL '1 second' WHERE id=$1", created.ID)
	call(0, "POST", download, proof(), 404)
	if !strings.Contains(call(0, "GET", path, "", 200).Body.String(), "expired") {
		t.Fatal("expired status")
	}
	if err = s.expireDataExports(ctx); err != nil {
		t.Fatal(err)
	}
	if err = db.QueryRow(ctx, "SELECT count(*) FROM account_data_export_chunks WHERE export_id=$1", created.ID).Scan(&n); err != nil || n != 0 {
		t.Fatal("expired archive retained", n, err)
	}

	t.Run("request and download commit faults preserve recovery proofs", func(t *testing.T) {
		// Reuse the second actor after the first archive expired, without
		// consuming any of the first actor's rate budget or credentials.
		codes, hashes, err := newRecoveryCodes()
		if err != nil {
			t.Fatal(err)
		}
		secret, _, err := newTwoFactorSecret()
		if err != nil {
			t.Fatal(err)
		}
		encrypted, err := encryptTwoFactorSecret(s.totpKey, secret, ids[1])
		if err != nil {
			t.Fatal(err)
		}
		exec("INSERT INTO user_two_factor(user_id,secret_encrypted,enabled,recovery_hashes) VALUES($1,$2,TRUE,$3)", ids[1], encrypted, hashes)
		snapshot := func(uid int64, excludedSession ...string) string {
			t.Helper()
			excluded := ""
			if len(excludedSession) > 0 {
				excluded = excludedSession[0]
			}
			var v string
			if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
				'factor',(SELECT to_jsonb(f) FROM user_two_factor f WHERE user_id=$1),
				'exports',(SELECT COALESCE(jsonb_agg(to_jsonb(e) ORDER BY id),'[]') FROM account_data_exports e WHERE user_id=$1),
				'chunks',(SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY c.export_id,c.part),'[]') FROM account_data_export_chunks c JOIN account_data_exports e ON e.id=c.export_id WHERE e.user_id=$1),
				'events',(SELECT COALESCE(jsonb_agg(to_jsonb(e) ORDER BY id),'[]') FROM account_security_events e WHERE user_id=$1),
				'sessions',(SELECT COALESCE(jsonb_agg(to_jsonb(s) ORDER BY token_hash),'[]') FROM auth_sessions s WHERE user_id=$1 AND session_id::text<>$2))::text`, uid, excluded).Scan(&v); err != nil {
				t.Fatal("cannot snapshot export fixture", err)
			}
			return v
		}
		other := snapshot(ids[0])
		proof := func(code string) string {
			return fmt.Sprintf(`{"password":%q,"twoFactorCode":%q}`, pw, code)
		}
		fault := func(kind, endpoint, code string) {
			t.Helper()
			before := snapshot(ids[1])
			name := fmt.Sprintf("export_audit_commit_fault_%d", ids[1])
			exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture export audit fault'; END $$")
			defer exec("DROP FUNCTION " + name + "()")
			exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER INSERT ON account_security_events DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.user_id=%d AND NEW.kind='%s') EXECUTE FUNCTION %s()", name, ids[1], kind, name))
			defer exec("DROP TRIGGER " + name + " ON account_security_events")
			w := call(1, "POST", endpoint, proof(code), 503)
			if w.Header().Get("Cache-Control") != "no-store" || w.Header().Get("Content-Disposition") != "" || !json.Valid(w.Body.Bytes()) || bytes.Contains(w.Body.Bytes(), []byte(code)) {
				t.Fatal("failed export exposed archive or recovery proof")
			}
			if snapshot(ids[1]) != before || snapshot(ids[0]) != other {
				t.Fatal("failed export altered durable state")
			}
		}
		checkProofs := func(want []string, requestCount, downloadCount int) {
			t.Helper()
			var got []string
			var requested, downloaded int
			if err := db.QueryRow(ctx, "SELECT recovery_hashes FROM user_two_factor WHERE user_id=$1", ids[1]).Scan(&got); err != nil || !slices.Equal(got, want) {
				t.Fatal("unexpected recovery credential consumption")
			}
			if err := db.QueryRow(ctx, "SELECT count(*) FILTER(WHERE kind='data_export_requested'),count(*) FILTER(WHERE kind='data_export_downloaded') FROM account_security_events WHERE user_id=$1", ids[1]).Scan(&requested, &downloaded); err != nil || requested != requestCount || downloaded != downloadCount {
				t.Fatal("unexpected export audit count")
			}
		}
		fault("data_export_requested", base, codes[0])
		checkProofs(hashes, 0, 0)
		var queued struct {
			ID     int64
			Status string
		}
		if err := json.Unmarshal(call(1, "POST", base, proof(codes[0]), 202).Body.Bytes(), &queued); err != nil || queued.ID < 1 || queued.Status != "queued" {
			t.Fatal("request retry did not create export")
		}
		checkProofs(hashes[1:], 1, 0)
		var count int
		if err := db.QueryRow(ctx, "SELECT count(*) FROM account_data_exports WHERE user_id=$1", ids[1]).Scan(&count); err != nil || count != 1 {
			t.Fatal("request retry created duplicate exports")
		}
		if worked, err := s.processOneDataExport(ctx, store); err != nil || !worked {
			t.Fatal("retry archive build failed", err)
		}
		var archive []byte
		if err := db.QueryRow(ctx, "SELECT COALESCE(string_agg(content,''::bytea ORDER BY part),''::bytea) FROM account_data_export_chunks WHERE export_id=$1", queued.ID).Scan(&archive); err != nil || len(archive) == 0 {
			t.Fatal("retry archive missing")
		}
		endpoint := fmt.Sprintf("%s/%d/download", base, queued.ID)
		fault("data_export_downloaded", endpoint, codes[1])
		checkProofs(hashes[1:], 1, 0)
		w := call(1, "POST", endpoint, proof(codes[1]), 200)
		if w.Header().Get("Cache-Control") != "no-store" || !bytes.Equal(w.Body.Bytes(), archive) {
			t.Fatal("download retry did not return exact committed archive")
		}
		checkProofs(hashes[2:], 1, 1)
		call(1, "POST", endpoint, proof(codes[1]), 401)
		checkProofs(hashes[2:], 1, 1)
		if snapshot(ids[0]) != other {
			t.Fatal("other account export or credentials changed")
		}
		t.Run("revoked device waiting for account lock cannot download", func(t *testing.T) {
			first, err := authx.Parse(s.jwtSecret, tokens[1])
			if err != nil || first.UserID != ids[1] {
				t.Fatal("invalid original fixture session")
			}
			var sid string
			if err := db.QueryRow(ctx, "INSERT INTO auth_sessions(token_hash,user_id,expires_at) VALUES($1,$2,NOW()+INTERVAL '1 hour') RETURNING session_id::text", uuid.NewString(), ids[1]).Scan(&sid); err != nil {
				t.Fatal(err)
			}
			keys := []string{
				fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[1], sid),
				fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[1], sid),
			}
			if n, err := rdb.Exists(ctx, keys...).Result(); err != nil || n != 0 {
				t.Fatal("second device cache keys occupied", err)
			}
			sessionKeys = append(sessionKeys, keys...)
			second, err := authx.Sign(s.jwtSecret, ids[1], first.Username, first.DisplayName, sid)
			if err != nil {
				t.Fatal(err)
			}
			before := snapshot(ids[1], first.SessionID)
			wait, stop := context.WithTimeout(ctx, 10*time.Second)
			defer stop()
			holder, err := db.Begin(wait)
			if err != nil {
				t.Fatal(err)
			}
			defer holder.Rollback(context.Background())
			var locked int64
			if err := holder.QueryRow(wait, "SELECT id FROM users WHERE id=$1 FOR UPDATE", ids[1]).Scan(&locked); err != nil || locked != ids[1] {
				t.Fatal("cannot hold exact account row", err)
			}
			var pid int
			if err := holder.QueryRow(wait, "SELECT pg_backend_pid()").Scan(&pid); err != nil {
				t.Fatal(err)
			}
			result := make(chan *httptest.ResponseRecorder, 1)
			go func() {
				r := httptest.NewRequest("POST", endpoint, strings.NewReader(proof(codes[2]))).WithContext(wait)
				r.RemoteAddr = remote
				r.Header.Set("Authorization", "Bearer "+tokens[1])
				w := httptest.NewRecorder()
				mux.ServeHTTP(w, r)
				result <- w
			}()
			observed := false
			for wait.Err() == nil {
				if err = db.QueryRow(wait, `SELECT EXISTS(SELECT 1 FROM pg_stat_activity
				 WHERE datname=current_database() AND $1::int=ANY(pg_blocking_pids(pid))
				 AND query LIKE '%FROM users WHERE id=$1 FOR UPDATE%' AND wait_event_type='Lock')`, pid).Scan(&observed); err != nil || observed {
					break
				}
				time.Sleep(5 * time.Millisecond)
			}
			if observed && err == nil {
				var affected int64
				tag, e := holder.Exec(wait, "DELETE FROM auth_sessions WHERE user_id=$1 AND session_id=$2::uuid", ids[1], first.SessionID)
				affected = tag.RowsAffected()
				if e != nil || affected != 1 {
					err = fmt.Errorf("could not revoke exact session: %v", e)
				}
			}
			if observed && err == nil {
				err = holder.Commit(wait)
			} else {
				_ = holder.Rollback(context.Background())
			}
			var denied *httptest.ResponseRecorder
			select {
			case denied = <-result:
			case <-wait.Done():
				t.Fatal("waiting request did not finish")
			}
			if !observed || err != nil {
				t.Fatal("could not establish real account-lock wait", err)
			}
			if denied.Code != 401 || denied.Header().Get("Cache-Control") != "no-store" || denied.Header().Get("Content-Disposition") != "" || !json.Valid(denied.Body.Bytes()) {
				t.Fatal("revoked in-flight session obtained export")
			}
			// Deliberately invalidate the cache only after the ordered database
			// revocation check, as the middleware may have admitted this request.
			if err := authx.InvalidateSessions(ctx, rdb, ids[1], first.SessionID); err != nil {
				t.Fatal(err)
			}
			if snapshot(ids[1], first.SessionID) != before || snapshot(ids[0]) != other {
				t.Fatal("denied download changed archive, factor, audit or surviving session")
			}
			active, err := authx.SessionActive(ctx, db, first)
			if err != nil || active {
				t.Fatal("revoked database session remained active")
			}
			checkProofs(hashes[2:], 1, 1)
			call(1, "POST", endpoint, proof(codes[2]), 401)
			tokens[1] = second
			if w := call(1, "POST", endpoint, proof(codes[2]), 200); !bytes.Equal(w.Body.Bytes(), archive) {
				t.Fatal("surviving device did not obtain exact archive")
			}
			checkProofs(hashes[3:], 1, 2)
			if snapshot(ids[0]) != other {
				t.Fatal("surviving device changed other account")
			}
		})
	})
}
