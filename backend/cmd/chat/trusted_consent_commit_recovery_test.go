package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/redis/go-redis/v9"
)

func TestTrustedConsentCommitRecoveryIntegration(t *testing.T) {
	f := newInviteIntegrationFixture(t)
	const secret = "synthetic-trusted-consent-recovery"
	exec := func(t *testing.T, query string, args ...any) {
		t.Helper()
		if _, err := f.db.Exec(f.ctx, query, args...); err != nil {
			t.Fatal(err)
		}
	}
	cleanupSQL := func(t *testing.T, query string, args ...any) {
		t.Cleanup(func() {
			ctx, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if _, err := f.db.Exec(ctx, query, args...); err != nil {
				t.Error(err)
			}
		})
	}
	var tokens [5]string
	for i, user := range f.users {
		var name string
		if err := f.db.QueryRow(f.ctx, "SELECT username FROM users WHERE id=$1", user).Scan(&name); err != nil {
			t.Fatal(err)
		}
		sid := uuid.NewString()
		exec(t, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", "trusted-consent-fixture-"+sid, user, sid)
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
			ctx, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if e := f.rdb.Del(ctx, active, revoked).Err(); e != nil {
				t.Error(e)
			}
		})
	}
	exec(t, "INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')", f.users[0], f.users[1])
	s := &server{db: f.db, redis: f.rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.registerTrustedContacts(mux)
	s.registerTrustedLocations(mux)
	s.registerSafetyAlerts(mux)
	invite := fmt.Sprintf("/api/users/%d/trusted-contact", f.users[1])
	accept := fmt.Sprintf("/api/users/%d/trusted-contact/accept", f.users[0])
	const contacts = "/api/users/trusted-contacts"
	const location = "/api/chat/trusted-location"
	peer := fmt.Sprintf("%s/%d", location, f.users[0])
	const point = `{"latitude":12.34,"longitude":56.78}`
	const both = `{"receiveSafety":true,"receiveEmergencyLocation":true}`
	const safetyOnly = `{"receiveSafety":true,"receiveEmergencyLocation":false}`
	acceptBody := func(version int64, location bool) string {
		return fmt.Sprintf(`{"version":%d,"receiveSafety":true,"receiveEmergencyLocation":%t}`, version, location)
	}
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
	var channels [3]<-chan *redis.Message
	for i := range channels {
		sub := f.rdb.Subscribe(f.ctx, userChannel(f.users[i]))
		defer sub.Close()
		if _, err := sub.Receive(f.ctx); err != nil {
			t.Fatal(err)
		}
		channels[i] = sub.Channel()
	}
	events := func(t *testing.T, want map[int]string) {
		t.Helper()
		for i, ch := range channels {
			marker := fmt.Sprintf("trusted-consent-fixture-%d-%d-%d", f.users[0], i, time.Now().UnixNano())
			ctx, stop := context.WithTimeout(f.ctx, 3*time.Second)
			if n, e := f.rdb.Publish(ctx, userChannel(f.users[i]), marker).Result(); e != nil || n < 1 {
				stop()
				t.Fatal("fixture marker failed", e)
			}
			count := 0
		read:
			for {
				select {
				case m, ok := <-ch:
					if !ok || m == nil {
						stop()
						t.Fatal("fixture subscription closed")
					}
					if m.Payload == marker {
						break read
					}
					var event realtimeEvent
					if json.Unmarshal([]byte(m.Payload), &event) != nil || event.Type != want[i] || event.ConversationID != 0 {
						stop()
						t.Fatalf("unexpected consent event actor%d", i)
					}
					count++
				case <-ctx.Done():
					stop()
					t.Fatal("fixture marker timeout")
				}
			}
			stop()
			n := 0
			if want[i] != "" {
				n = 1
			}
			if count != n {
				t.Fatalf("actor%d event count=%d want=%d", i, count, n)
			}
		}
	}
	fault := func(t *testing.T, name, event string) {
		t.Helper()
		ident := pgx.Identifier{fmt.Sprintf("trusted_consent_recovery_%d_%s", f.users[0], name)}.Sanitize()
		exec(t, "CREATE FUNCTION "+ident+"() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture trusted consent commit fault'; END $$")
		cleanupSQL(t, "DROP FUNCTION "+ident+"()")
		exec(t, fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON trusted_contacts DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.owner_id=%d AND NEW.contact_id=%d) EXECUTE FUNCTION %s()", ident, event, f.users[0], f.users[1], ident))
		cleanupSQL(t, "DROP TRIGGER "+ident+" ON trusted_contacts")
	}
	durable := func(t *testing.T) string {
		t.Helper()
		var raw string
		if e := f.db.QueryRow(f.ctx, `SELECT jsonb_build_object(
		 'contact',(SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY contact_id),'[]'::jsonb) FROM trusted_contacts t WHERE owner_id=$1),
		 'location',(SELECT COALESCE(jsonb_agg(to_jsonb(l)),'[]'::jsonb) FROM trusted_live_locations l WHERE owner_id=$1),
		 'alerts',(SELECT COALESCE(jsonb_agg(to_jsonb(a) ORDER BY id),'[]'::jsonb) FROM safety_alerts a WHERE sender_id=$1),
		 'recipients',(SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY r.id),'[]'::jsonb) FROM safety_alert_recipients r JOIN safety_alerts a ON a.id=r.alert_id WHERE a.sender_id=$1))::text`, f.users[0]).Scan(&raw); e != nil {
			t.Fatal(e)
		}
		return raw
	}
	checkContact := func(t *testing.T, wantStatus string, wantVersion int64, wantSafety, wantLocation bool) {
		t.Helper()
		for i := 0; i < 3; i++ {
			var result struct{ Outgoing, Incoming []trustedContact }
			if json.Unmarshal(call(t, i, http.MethodGet, contacts, "", 200), &result) != nil {
				t.Fatal("invalid trusted contact list")
			}
			got := result.Outgoing
			if i == 1 {
				got = result.Incoming
			}
			if i == 2 || wantStatus == "" {
				if len(result.Outgoing)+len(result.Incoming) != 0 {
					t.Fatal("unexpected trusted contact")
				}
				continue
			}
			if len(got) != 1 {
				t.Fatal("trusted contact missing")
			}
			v := got[0]
			if v.OwnerID != f.users[0] || v.ContactID != f.users[1] || v.Status != wantStatus || v.Version != wantVersion || v.ReceiveSafety != wantSafety || v.ReceiveEmergencyLocation != wantLocation {
				t.Fatal("trusted consent projection mismatch")
			}
		}
	}
	readContact := func(t *testing.T, raw []byte) trustedContact {
		t.Helper()
		var c trustedContact
		if json.Unmarshal(raw, &c) != nil || c.Version <= 0 || c.OwnerID != f.users[0] || c.ContactID != f.users[1] {
			t.Fatal("invalid consent response")
		}
		return c
	}
	noLocation := func(t *testing.T) {
		t.Helper()
		f.count(t, 0, "SELECT count(*) FROM trusted_live_locations WHERE owner_id=$1", f.users[0])
		var v trustedLocation
		if json.Unmarshal(call(t, 0, http.MethodGet, location, "", 200), &v) != nil || v.Active || v.Coordinates != nil {
			t.Fatal("inactive location exposed")
		}
		call(t, 1, http.MethodGet, peer, "", 404)
		call(t, 2, http.MethodGet, peer, "", 404)
	}
	empty := durable(t)
	t.Run("invite commit failure", func(t *testing.T) {
		fault(t, "invite", "INSERT")
		call(t, 0, http.MethodPut, invite, both, 503)
		checkContact(t, "", 0, false, false)
		if durable(t) != empty {
			t.Fatal("failed invite changed durable state")
		}
		events(t, nil)
	})
	if t.Failed() {
		return
	}
	pending := readContact(t, call(t, 0, http.MethodPut, invite, both, 201))
	checkContact(t, "pending", pending.Version, false, false)
	events(t, map[int]string{0: "trusted-contact.updated", 1: "trusted-contact.updated"})
	beforeAccept := durable(t)
	t.Run("accept commit failure", func(t *testing.T) {
		fault(t, "accept", "UPDATE")
		call(t, 1, http.MethodPost, accept, acceptBody(pending.Version, true), 503)
		checkContact(t, "pending", pending.Version, false, false)
		noLocation(t)
		if durable(t) != beforeAccept {
			t.Fatal("failed acceptance changed state")
		}
		events(t, nil)
	})
	if t.Failed() {
		return
	}
	readContact(t, call(t, 1, http.MethodPost, accept, acceptBody(pending.Version, true), 200))
	checkContact(t, "accepted", pending.Version, true, true)
	events(t, map[int]string{0: "trusted-contact.updated", 1: "trusted-contact.updated"})
	call(t, 0, http.MethodPost, location, point, 201)
	locOwner := call(t, 0, http.MethodGet, location, "", 200)
	locPeer := call(t, 1, http.MethodGet, peer, "", 200)
	call(t, 2, http.MethodGet, peer, "", 404)
	const alertAPI = "/api/chat/safety-alerts"
	var oldAlert safetyAlertResult
	if e := json.Unmarshal(call(t, 0, http.MethodPost, alertAPI, `{"clientId":"consent-before","kind":"help","shareLocation":true,"latitude":12.34,"longitude":56.78}`, 207), &oldAlert); e != nil || oldAlert.ID <= 0 || len(oldAlert.Recipients) != 1 || !oldAlert.Recipients[0].LocationShared {
		t.Fatal("fixture old alert missing", e)
	}
	events(t, map[int]string{1: "feed.notification.updated"})
	alertPath := fmt.Sprintf("%s/%d", alertAPI, oldAlert.ID)
	alertOwner := call(t, 0, http.MethodGet, alertPath, "", 200)
	alertPeer := call(t, 1, http.MethodGet, alertPath, "", 200)
	call(t, 2, http.MethodGet, alertPath, "", 404)
	active := durable(t)
	t.Run("consent revision commit failure", func(t *testing.T) {
		fault(t, "revision", "UPDATE")
		call(t, 0, http.MethodPut, invite, safetyOnly, 503)
		checkContact(t, "accepted", pending.Version, true, true)
		if durable(t) != active || !bytes.Equal(call(t, 0, http.MethodGet, location, "", 200), locOwner) || !bytes.Equal(call(t, 1, http.MethodGet, peer, "", 200), locPeer) || !bytes.Equal(call(t, 0, http.MethodGet, alertPath, "", 200), alertOwner) || !bytes.Equal(call(t, 1, http.MethodGet, alertPath, "", 200), alertPeer) {
			t.Fatal("failed revision changed live location, consent or alert")
		}
		events(t, nil)
	})
	if t.Failed() {
		return
	}
	revised := readContact(t, call(t, 0, http.MethodPut, invite, safetyOnly, 200))
	if revised.Version == pending.Version || revised.RequestedLocation || !revised.RequestedSafety || revised.AcceptedAt != nil {
		t.Fatal("consent revision not reset")
	}
	checkContact(t, "pending", revised.Version, false, false)
	noLocation(t)
	call(t, 1, http.MethodGet, alertPath, "", 404)
	events(t, map[int]string{0: "trusted-contact.updated", 1: "trusted-contact.updated"})
	afterRevision := durable(t)
	call(t, 1, http.MethodPost, accept, acceptBody(pending.Version, true), 409)
	if durable(t) != afterRevision {
		t.Fatal("stale acceptance mutated consent")
	}
	events(t, nil)
	readContact(t, call(t, 1, http.MethodPost, accept, acceptBody(revised.Version, false), 200))
	checkContact(t, "accepted", revised.Version, true, false)
	events(t, map[int]string{0: "trusted-contact.updated", 1: "trusted-contact.updated"})
	noLocation(t)
	call(t, 0, http.MethodPost, location, point, 403)
	call(t, 1, http.MethodGet, alertPath, "", 404)
	var fresh safetyAlertResult
	if e := json.Unmarshal(call(t, 0, http.MethodPost, alertAPI, `{"clientId":"consent-after","kind":"safe"}`, 207), &fresh); e != nil || fresh.ID == oldAlert.ID || len(fresh.Recipients) != 1 || fresh.Recipients[0].UserID != f.users[1] || fresh.Recipients[0].LocationShared {
		t.Fatal("new permission did not limit alert", e)
	}
	events(t, map[int]string{1: "feed.notification.updated"})
	raw := call(t, 1, http.MethodGet, fmt.Sprintf("%s/%d", alertAPI, fresh.ID), "", 200)
	var projection map[string]any
	if json.Unmarshal(raw, &projection) != nil || projection["coordinates"] != nil {
		t.Fatal("safety-only alert exposed coordinates")
	}
	f.count(t, 2, "SELECT count(*) FROM safety_alerts WHERE sender_id=$1", f.users[0])
	f.count(t, 0, "SELECT count(*) FROM visible_safety_alert_recipients WHERE alert_id=$1", oldAlert.ID)
	f.count(t, 1, "SELECT count(*) FROM visible_safety_alert_recipients WHERE alert_id=$1 AND user_id=$2 AND NOT location_granted", fresh.ID, f.users[1])
}
