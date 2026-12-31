package main

import (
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

func TestContactMetadataIntegration(t *testing.T) {
	dbURL := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dbURL == "" {
		t.Skip("isolated postgres required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dbURL)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	const secret = "contact-metadata-recovery-fixture"
	s := &server{db: db, jwtSecret: secret}
	ids := make([]int64, 3)
	tokens := make([]string, 4)
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	session := func(id int64, name string) string {
		t.Helper()
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", sid+"-fixture", id, sid)
		token, err := authx.Sign(secret, id, name, name, sid)
		if err != nil {
			t.Fatal(err)
		}
		return token
	}
	for i := range ids {
		name := fmt.Sprintf("customcontact_%d_%d", time.Now().UnixNano(), i)
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
			VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(ctx, "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i] = session(ids[i], name)
		if i == 0 {
			tokens[3] = session(ids[i], name)
		}
	}
	low, high := orderedUserPair(ids[0], ids[1])
	if _, err := db.Exec(ctx, `INSERT INTO friend_connections(user_low,user_high,requested_by,status)
		VALUES($1,$2,$1,'accepted')`, low, high); err != nil {
		t.Fatal(err)
	}
	call := func(actor int, method string, id int64, body string, handler http.HandlerFunc, want int) *httptest.ResponseRecorder {
		t.Helper()
		r := httptest.NewRequest(method, "/api/contacts", strings.NewReader(body))
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		if id > 0 {
			r.SetPathValue("id", fmt.Sprint(id))
		}
		w := httptest.NewRecorder()
		authx.SessionMiddleware(secret, db, handler).ServeHTTP(w, r.WithContext(ctx))
		if w.Code != want {
			t.Fatalf("actor %d %s got %d want %d: %s", actor, method, w.Code, want, w.Body.String())
		}
		if w.Header().Get("Cache-Control") != "no-store" {
			t.Fatal("private contacts must not be cached")
		}
		return w
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'metadata',(SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY owner_id,contact_id),'[]') FROM friend_contact_metadata m WHERE owner_id=ANY($1) OR contact_id=ANY($1)),
 'connections',(SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY user_low,user_high),'[]') FROM friend_connections c WHERE user_low=ANY($1) OR user_high=ANY($1)),
 'blocks',(SELECT COALESCE(jsonb_agg(to_jsonb(b) ORDER BY blocker_id,blocked_id),'[]') FROM user_blocks b WHERE blocker_id=ANY($1) OR blocked_id=ANY($1)))::text`, ids).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	views := func() []string {
		t.Helper()
		var result []string
		for actor := range tokens {
			result = append(result, call(actor, "GET", 0, "", s.listContactMetadata, 200).Body.String())
		}
		return result
	}
	fault := func(change string, attempt func()) {
		t.Helper()
		before, priorViews := snapshot(), views()
		name := fmt.Sprintf("contact_metadata_commit_%d", ids[0])
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture contact metadata commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON friend_contact_metadata DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.owner_id=%d AND NEW.contact_id=%d) EXECUTE FUNCTION %s()", name, change, ids[0], ids[1], name))
		defer exec("DROP TRIGGER " + name + " ON friend_contact_metadata")
		attempt()
		if before != snapshot() || !slices.Equal(priorViews, views()) {
			t.Fatal("failed contact edit changed durable state or private views")
		}
	}
	payload := `{"nickname":"Bạn thân của A","note":"Ghi chú riêng tư A","favorite":true}`
	call(0, "PUT", ids[2], payload, s.updateContactMetadata, 404)
	call(0, "PUT", ids[0], payload, s.updateContactMetadata, 400)
	call(0, "PUT", ids[1], `{"favorite":true}`, s.updateContactMetadata, 400)
	call(0, "PUT", ids[1], `{"nickname":"x","note":"","favorite":false,"unknown":"bad"}`, s.updateContactMetadata, 400)
	fault("INSERT", func() { call(0, "PUT", ids[1], payload, s.updateContactMetadata, 503) })
	res := call(0, "PUT", ids[1], payload, s.updateContactMetadata, 200)
	var saved contactMetadata
	if json.Unmarshal(res.Body.Bytes(), &saved) != nil || saved.ID != ids[1] || saved.Nickname != "Bạn thân của A" || !saved.Favorite {
		t.Fatal("invalid contact metadata")
	}
	res = call(0, "GET", 0, "", s.listContactMetadata, 200)
	var aItems []contactMetadata
	if json.Unmarshal(res.Body.Bytes(), &aItems) != nil || len(aItems) != 1 || aItems[0].Note != "Ghi chú riêng tư A" {
		t.Fatalf("A lost private note: %s", res.Body.String())
	}
	res = call(1, "GET", 0, "", s.listContactMetadata, 200)
	var bItems []contactMetadata
	if json.Unmarshal(res.Body.Bytes(), &bItems) != nil || len(bItems) != 1 || bItems[0].Note != "" || bItems[0].Nickname != "" {
		t.Fatalf("B saw A private notes: %s", res.Body.String())
	}
	call(1, "PUT", ids[0], `{"nickname":"Bạn của B","note":"Riêng B","favorite":false}`, s.updateContactMetadata, 200)
	res = call(0, "GET", 0, "", s.listContactMetadata, 200)
	if json.Unmarshal(res.Body.Bytes(), &aItems) != nil || aItems[0].Nickname != "Bạn thân của A" {
		t.Fatal("B changed A nickname")
	}
	other := call(1, "GET", 0, "", s.listContactMetadata, 200).Body.String()
	change := `{"nickname":"Trek 東京","note":"Ghi chú mới ☂","favorite":false}`
	fault("UPDATE", func() { call(3, "PUT", ids[1], change, s.updateContactMetadata, 503) })
	call(3, "PUT", ids[1], change, s.updateContactMetadata, 200)
	after := views()
	if after[0] != after[3] || after[1] != other || strings.TrimSpace(after[2]) != "[]" {
		t.Fatal("private metadata was not synchronized or leaked to another account")
	}
	if json.Unmarshal([]byte(after[0]), &aItems) != nil || len(aItems) != 1 || aItems[0].Nickname != "Trek 東京" || aItems[0].Note != "Ghi chú mới ☂" || aItems[0].Favorite {
		t.Fatal("edited private metadata not reflected")
	}
	clear := `{"nickname":"","note":"","favorite":false}`
	fault("UPDATE", func() { call(0, "PUT", ids[1], clear, s.updateContactMetadata, 503) })
	// Both directions of blocking hide private metadata without mutating it.
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[1], ids[0])
	blocked := snapshot()
	call(3, "PUT", ids[1], clear, s.updateContactMetadata, 404)
	call(1, "PUT", ids[0], payload, s.updateContactMetadata, 404)
	for _, v := range views() {
		if strings.TrimSpace(v) != "[]" {
			t.Fatal("reverse block leaked contact")
		}
	}
	if snapshot() != blocked {
		t.Fatal("blocked write altered private metadata")
	}
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[1], ids[0])
	if !slices.Equal(after, views()) {
		t.Fatal("unblock failed to restore prior private projections")
	}
	if _, err := db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[0], ids[1]); err != nil {
		t.Fatal(err)
	}
	call(0, "PUT", ids[1], payload, s.updateContactMetadata, 404)
	res = call(0, "GET", 0, "", s.listContactMetadata, 200)
	if res.Body.String() != "[]\n" && strings.TrimSpace(res.Body.String()) != "[]" {
		t.Fatalf("blocked contact leaked: %s", res.Body.String())
	}
}
