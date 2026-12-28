package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

func TestTrustedLocationCommitRecoveryIntegration(t *testing.T) {
	f := newInviteIntegrationFixture(t)
	const secret = "synthetic-location-recovery"
	exec := func(t *testing.T, query string, args ...any) {
		t.Helper()
		if _, err := f.db.Exec(f.ctx, query, args...); err != nil {
			t.Fatal(err)
		}
	}
	cleanupSQL := func(t *testing.T, query string) {
		t.Cleanup(func() {
			c, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if _, err := f.db.Exec(c, query); err != nil {
				t.Error(err)
			}
		})
	}
	var tokens, sessions [6]string
	for i := range tokens {
		owner := i
		if i == 5 {
			owner = 0
		}
		user := f.users[owner]
		var name string
		if err := f.db.QueryRow(f.ctx, "SELECT username FROM users WHERE id=$1", user).Scan(&name); err != nil {
			t.Fatal(err)
		}
		sid := uuid.NewString()
		sessions[i] = sid
		exec(t, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", "location-recovery-fixture-"+sid, user, sid)
		token, err := authx.Sign(secret, user, name, name, sid)
		if err != nil {
			t.Fatal(err)
		}
		tokens[i] = token
		active := fmt.Sprintf("chatnet:auth:session:active:%d:%s", user, sid)
		revoked := fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", user, sid)
		if n, e := f.rdb.Exists(f.ctx, active, revoked).Result(); e != nil || n != 0 {
			t.Fatal("fixture session cache occupied", e)
		}
		t.Cleanup(func() {
			c, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if e := f.rdb.Del(c, active, revoked).Err(); e != nil {
				t.Error(e)
			}
		})
	}
	for i := 1; i <= 3; i++ {
		exec(t, "INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')", f.users[0], f.users[i])
		if i == 3 {
			exec(t, "INSERT INTO trusted_contacts(owner_id,contact_id,friend_low,friend_high,requested_safety,requested_location) VALUES($1,$2,LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),true,true)", f.users[0], f.users[i])
		} else {
			exec(t, "INSERT INTO trusted_contacts(owner_id,contact_id,friend_low,friend_high,requested_safety,requested_location,status,receive_safety,receive_location,accepted_at) VALUES($1,$2,LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),true,true,'accepted',true,$3,NOW())", f.users[0], f.users[i], i == 1)
		}
	}
	s := &server{db: f.db, redis: f.rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.registerTrustedLocations(mux)
	const base = "/api/chat/trusted-location"
	peer := fmt.Sprintf("%s/%d", base, f.users[0])
	const initialPoint = `{"latitude":12.34,"longitude":56.78,"durationMinutes":120}`
	const nextPoint = `{"latitude":21.12,"longitude":43.21}`
	call := func(t *testing.T, actor int, method, path, body string, want int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(f.ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("actor=%d method=%s HTTP%d want%d", actor, method, w.Code, want)
		}
		return w.Body.Bytes()
	}
	type snapshot struct {
		raw, peer []byte
		db        string
		location  trustedLocation
	}
	durable := func(t *testing.T) string {
		t.Helper()
		var out string
		if e := f.db.QueryRow(f.ctx, "SELECT COALESCE((SELECT to_jsonb(l)::text FROM trusted_live_locations l WHERE owner_id=$1),'absent')", f.users[0]).Scan(&out); e != nil {
			t.Fatal(e)
		}
		return out
	}
	inactive := func(t *testing.T, rows int) {
		t.Helper()
		f.count(t, rows, "SELECT count(*) FROM trusted_live_locations WHERE owner_id=$1", f.users[0])
		for _, i := range []int{0, 5} {
			var v trustedLocation
			if e := json.Unmarshal(call(t, i, http.MethodGet, base, "", 200), &v); e != nil || v.OwnerID != f.users[0] || v.Active || v.Coordinates != nil || v.ExpiresAt != nil || v.UpdatedAt != nil || len(v.RecipientIDs) != 0 {
				t.Fatal("inactive owner view contains location", e)
			}
		}
		for i := 1; i <= 4; i++ {
			call(t, i, http.MethodGet, peer, "", 404)
		}
	}
	active := func(t *testing.T, lat, lon float64, session int) snapshot {
		t.Helper()
		f.count(t, 1, "SELECT count(*) FROM trusted_live_locations WHERE owner_id=$1 AND session_id=$2::uuid", f.users[0], sessions[session])
		out := snapshot{raw: call(t, 0, http.MethodGet, base, "", 200), peer: call(t, 1, http.MethodGet, peer, "", 200), db: durable(t)}
		if !bytes.Equal(out.raw, call(t, 5, http.MethodGet, base, "", 200)) {
			t.Fatal("owner sessions differ")
		}
		v := &out.location
		if e := json.Unmarshal(out.raw, v); e != nil || !v.Active || v.OwnerID != f.users[0] || v.Coordinates == nil || !v.Coordinates.valid() || *v.Coordinates.Latitude != lat || *v.Coordinates.Longitude != lon || v.ExpiresAt == nil || v.UpdatedAt == nil || len(v.RecipientIDs) != 1 || v.RecipientIDs[0] != f.users[1] {
			t.Fatal("owner location mismatch", e)
		}
		var p trustedLocation
		if e := json.Unmarshal(out.peer, &p); e != nil || !p.Active || p.OwnerID != v.OwnerID || p.Coordinates == nil || !p.Coordinates.valid() || *p.Coordinates.Latitude != lat || *p.Coordinates.Longitude != lon || len(p.RecipientIDs) != 0 || p.ExpiresAt == nil || !p.ExpiresAt.Equal(*v.ExpiresAt) || p.UpdatedAt == nil || !p.UpdatedAt.Equal(*v.UpdatedAt) {
			t.Fatal("recipient projection mismatch", e)
		}
		for i := 2; i <= 4; i++ {
			call(t, i, http.MethodGet, peer, "", 404)
		}
		return out
	}
	same := func(t *testing.T, a, b snapshot) {
		t.Helper()
		if !bytes.Equal(a.raw, b.raw) || !bytes.Equal(a.peer, b.peer) || a.db != b.db {
			t.Fatal("failed operation changed active snapshot")
		}
	}
	fault := func(t *testing.T, name, event, row string) {
		t.Helper()
		ident := pgx.Identifier{fmt.Sprintf("location_recovery_%d_%s", f.users[0], name)}.Sanitize()
		exec(t, "CREATE FUNCTION "+ident+"() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture location commit fault'; END $$")
		cleanupSQL(t, "DROP FUNCTION "+ident+"()")
		exec(t, fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON trusted_live_locations DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s.owner_id=%d) EXECUTE FUNCTION %s()", ident, event, row, f.users[0], ident))
		cleanupSQL(t, "DROP TRIGGER "+ident+" ON trusted_live_locations")
	}
	inactive(t, 0)
	t.Run("start commit failure", func(t *testing.T) {
		fault(t, "start", "INSERT", "NEW")
		call(t, 0, http.MethodPost, base, initialPoint, 503)
		inactive(t, 0)
	})
	if t.Failed() {
		return
	}
	var created trustedLocation
	if e := json.Unmarshal(call(t, 0, http.MethodPost, base, initialPoint, 201), &created); e != nil || created.ExpiresAt == nil || created.UpdatedAt == nil || created.ExpiresAt.Sub(*created.UpdatedAt) != 2*time.Hour {
		t.Fatal("invalid initial TTL", e)
	}
	first := active(t, 12.34, 56.78, 0)
	// Advance only the fixture row's update timestamp through the minimum cadence.
	exec(t, "UPDATE trusted_live_locations SET updated_at=NOW()-interval '6 seconds' WHERE owner_id=$1", f.users[0])
	aged := active(t, 12.34, 56.78, 0)
	call(t, 5, http.MethodPut, base, nextPoint, 409)
	same(t, aged, active(t, 12.34, 56.78, 0))
	t.Run("update commit failure", func(t *testing.T) {
		fault(t, "update", "UPDATE", "NEW")
		call(t, 0, http.MethodPut, base, nextPoint, 503)
		same(t, aged, active(t, 12.34, 56.78, 0))
	})
	if t.Failed() {
		return
	}
	call(t, 0, http.MethodPut, base, nextPoint, 204)
	updated := active(t, 21.12, 43.21, 0)
	if !updated.location.ExpiresAt.Equal(*first.location.ExpiresAt) || !updated.location.UpdatedAt.After(*aged.location.UpdatedAt) {
		t.Fatal("update extended TTL or did not update timestamp")
	}
	call(t, 0, http.MethodPut, base, nextPoint, 429)
	same(t, updated, active(t, 21.12, 43.21, 0))
	t.Run("stop commit failure", func(t *testing.T) {
		fault(t, "stop", "DELETE", "OLD")
		call(t, 5, http.MethodDelete, base, "", 503)
		same(t, updated, active(t, 21.12, 43.21, 0))
	})
	if t.Failed() {
		return
	}
	call(t, 5, http.MethodDelete, base, "", 204)
	inactive(t, 0)
	call(t, 5, http.MethodDelete, base, "", 204)
	inactive(t, 0)
	call(t, 5, http.MethodPost, base, initialPoint, 201)
	active(t, 12.34, 56.78, 5)
	exec(t, "UPDATE trusted_live_locations SET expires_at=NOW()-interval '1 second' WHERE owner_id=$1", f.users[0])
	inactive(t, 1)
	expired := durable(t)
	t.Run("expiry cleanup commit failure", func(t *testing.T) {
		fault(t, "expire", "DELETE", "OLD")
		var pe *pgconn.PgError
		if e := s.expireTrustedLocations(f.ctx); !errors.As(e, &pe) || pe.Code != "P0001" || pe.Message != "fixture location commit fault" {
			t.Fatal("expiry did not reach injected commit failure", e)
		}
		inactive(t, 1)
		if durable(t) != expired {
			t.Fatal("failed cleanup changed expired row")
		}
	})
	if t.Failed() {
		return
	}
	if e := s.expireTrustedLocations(f.ctx); e != nil {
		t.Fatal(e)
	}
	inactive(t, 0)
	call(t, 5, http.MethodPut, base, nextPoint, 409)
	inactive(t, 0)
}
