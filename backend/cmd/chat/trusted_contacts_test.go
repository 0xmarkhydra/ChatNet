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
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestTrustedContactsIntegration(t *testing.T) {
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
	var ids [6]int64
	var tokens [6]string
	for i := range ids {
		name := fmt.Sprintf("tc_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign("trusted-test", ids[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	defer cleanupFixtureCallRevocations(t, db, ids[:])
	for i := 1; i <= 4; i++ {
		low, high := orderedUserPair(ids[0], ids[i])
		if _, err = db.Exec(ctx, "INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES($1,$2,$1,'accepted')", low, high); err != nil {
			t.Fatal(err)
		}
	}
	s := &server{db: db, redis: rdb}
	mux := http.NewServeMux()
	for path, h := range map[string]http.HandlerFunc{
		"GET /api/users/trusted-contacts": s.listTrustedContacts, "PUT /api/users/{id}/trusted-contact": s.inviteTrustedContact, "POST /api/users/{id}/trusted-contact/accept": s.acceptTrustedContact,
		"POST /api/users/{id}/trusted-contact/decline":      func(w http.ResponseWriter, r *http.Request) { s.removeTrustedContact(w, r, true) },
		"DELETE /api/users/{id}/trusted-contact/invitation": func(w http.ResponseWriter, r *http.Request) { s.removeTrustedContact(w, r, true) },
		"DELETE /api/users/{id}/trusted-contact":            func(w http.ResponseWriter, r *http.Request) { s.removeTrustedContact(w, r, false) },
		"POST /api/users/{id}/block":                        s.blockUser, "DELETE /api/friends/{id}": s.removeFriendConnection,
	} {
		mux.Handle(path, authx.Middleware("trusted-test", h))
	}
	path := func(i int, suffix string) string {
		return fmt.Sprintf("/api/users/%d/trusted-contact%s", ids[i], suffix)
	}
	request := func(actor int, method, path, body string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		req.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		return w
	}
	call := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		w := request(actor, method, path, body)
		if w.Code != status {
			t.Fatalf("%s %s: %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	const both = `{"receiveSafety":true,"receiveEmergencyLocation":true}`
	const loc = `{"receiveSafety":false,"receiveEmergencyLocation":true}`
	accept := func(actor, owner int, version int64, safety, location bool, status int) trustedContact {
		t.Helper()
		var x trustedContact
		b := fmt.Sprintf(`{"version":%d,"receiveSafety":%t,"receiveEmergencyLocation":%t}`, version, safety, location)
		raw := call(actor, "POST", path(owner, "/accept"), b, status)
		if status == 200 {
			if err := json.Unmarshal(raw, &x); err != nil {
				t.Fatal(err)
			}
		}
		return x
	}
	read := func(actor int) ([]trustedContact, []trustedContact) {
		t.Helper()
		var x struct{ Outgoing, Incoming []trustedContact }
		if err := json.Unmarshal(call(actor, "GET", "/api/users/trusted-contacts", "", 200), &x); err != nil {
			t.Fatal(err)
		}
		return x.Outgoing, x.Incoming
	}
	recipients := func(owner int, loc bool, want ...int64) {
		t.Helper()
		got, err := s.trustedSafetyRecipients(ctx, ids[owner], loc)
		if err != nil || len(got) != len(want) {
			t.Fatalf("recipients %v want %v %v", got, want, err)
		}
		for i, id := range want {
			if got[i] != id {
				t.Fatalf("recipient %v want %v", got, want)
			}
		}
	}
	call(0, "PUT", path(5, ""), both, 403)
	call(0, "PUT", path(0, ""), both, 400)
	call(0, "PUT", path(1, ""), `{"receiveSafety":false,"receiveEmergencyLocation":false}`, 400)
	start := make(chan struct{})
	type result struct {
		actor int
		w     *httptest.ResponseRecorder
	}
	results := make(chan result, 4)
	for i := 1; i <= 4; i++ {
		go func(i int) { <-start; results <- result{i, request(0, "PUT", path(i, ""), both)} }(i)
	}
	close(start)
	winners := []int{}
	versions := map[int]int64{}
	limit := 0
	for range 4 {
		p := <-results
		if p.w.Code == 201 {
			var c trustedContact
			if err = json.Unmarshal(p.w.Body.Bytes(), &c); err != nil || c.Status != "pending" || c.ReceiveSafety || c.ReceiveEmergencyLocation {
				t.Fatalf("invitation %+v %v", c, err)
			}
			winners = append(winners, p.actor)
			versions[p.actor] = c.Version
		} else if p.w.Code == 409 {
			limit++
		} else {
			t.Fatalf("invite status %d: %s", p.w.Code, p.w.Body.String())
		}
	}
	if len(winners) != 3 || limit != 1 {
		t.Fatalf("cap winners %v limit %d", winners, limit)
	}
	a, b, c := winners[0], winners[1], winners[2]
	out, _ := read(0)
	if len(out) != 3 {
		t.Fatalf("outgoing %+v", out)
	}
	recipients(0, false)
	recipients(0, true)
	accept(5, 0, versions[a], true, true, 404)
	accept(a, 0, versions[a], true, false, 200)
	accept(a, 0, versions[a], true, false, 200)
	accept(b, 0, versions[b], false, true, 200)
	recipients(0, false, ids[a])
	recipients(0, true, ids[b])
	call(0, "PUT", path(a, ""), both, 200)
	recipients(0, false, ids[a])
	var changed trustedContact
	if err = json.Unmarshal(call(0, "PUT", path(a, ""), loc, 200), &changed); err != nil || changed.Status != "pending" || changed.Version == versions[a] {
		t.Fatalf("new consent %+v %v", changed, err)
	}
	recipients(0, false)
	accept(a, 0, versions[a], true, false, 409)
	accept(a, 0, changed.Version, true, false, 409)
	accept(a, 0, changed.Version, false, true, 200)
	call(a, "DELETE", path(0, "/invitation"), "", 204)
	recipients(0, true, ids[b])
	var reinvited trustedContact
	if err = json.Unmarshal(call(0, "PUT", path(a, ""), loc, 201), &reinvited); err != nil || reinvited.Version == changed.Version {
		t.Fatalf("reinvite %+v %v", reinvited, err)
	}
	accept(a, 0, changed.Version, false, true, 409)
	accept(a, 0, reinvited.Version, false, true, 200)
	// Both directions are removed even though block preserves the accepted friend row.
	call(b, "PUT", path(0, ""), both, 201)
	call(0, "POST", fmt.Sprintf("/api/users/%d/block", ids[b]), "", 200)
	out, in := read(0)
	for _, x := range append(out, in...) {
		if x.ContactID == ids[b] || x.OwnerID == ids[b] {
			t.Fatalf("blocked contact leaked %+v", x)
		}
	}
	recipients(0, true, ids[a])
	call(0, "PUT", path(b, ""), both, 403)
	// Unfriend deletes the accepted pair, cascading both directions.
	call(c, "PUT", path(0, ""), both, 201)
	call(0, "DELETE", fmt.Sprintf("/api/friends/%d?direction=accepted", ids[c]), "", 200)
	out, in = read(0)
	for _, x := range append(out, in...) {
		if x.ContactID == ids[c] || x.OwnerID == ids[c] {
			t.Fatalf("unfriend retained %+v", x)
		}
	}
	call(a, "DELETE", path(0, "/invitation"), "", 204)
	recipients(0, true)
	recipients(0, false)
	var count int
	if err = db.QueryRow(ctx, "SELECT count(*) FROM trusted_contacts WHERE owner_id=$1 OR contact_id=$1", ids[0]).Scan(&count); err != nil || count != 0 {
		t.Fatalf("remaining %d %v", count, err)
	}
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
}
