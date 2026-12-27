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

func TestBlockCommitRecoveryIntegration(t *testing.T) {
	f := newInviteIntegrationFixture(t)
	const secret = "synthetic-block-recovery"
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
	var tokens [3]string
	for i := range tokens {
		user := f.users[i]
		var name string
		if err := f.db.QueryRow(f.ctx, "SELECT username FROM users WHERE id=$1", user).Scan(&name); err != nil {
			t.Fatal(err)
		}
		sid := uuid.NewString()
		exec(t, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", "block-recovery-fixture-"+sid, user, sid)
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
	s := &server{db: f.db, redis: f.rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.registerTrustedContacts(mux)
	s.registerTrustedLocations(mux)
	s.registerSafetyAlerts(mux)
	mux.Handle("POST /api/users/{id}/block", authx.CachedSessionMiddleware(secret, f.db, f.rdb, http.HandlerFunc(s.blockUser)))
	mux.Handle("DELETE /api/users/{id}/block", authx.CachedSessionMiddleware(secret, f.db, f.rdb, http.HandlerFunc(s.unblockUser)))
	mux.Handle("GET /api/users/blocked", authx.CachedSessionMiddleware(secret, f.db, f.rdb, http.HandlerFunc(s.listBlockedUsers)))
	invite := fmt.Sprintf("/api/users/%d/trusted-contact", f.users[1])
	accept := fmt.Sprintf("/api/users/%d/trusted-contact/accept", f.users[0])
	const contacts = "/api/users/trusted-contacts"
	const location = "/api/chat/trusted-location"
	peer := fmt.Sprintf("%s/%d", location, f.users[0])
	const point = `{"latitude":12.34,"longitude":56.78}`
	const both = `{"receiveSafety":true,"receiveEmergencyLocation":true}`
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
	events := func(t *testing.T, want map[int][]string) {
		t.Helper()
		for i, ch := range channels {
			marker := fmt.Sprintf("block-recovery-fixture-%d-%d-%d", f.users[0], i, time.Now().UnixNano())
			ctx, stop := context.WithTimeout(f.ctx, 3*time.Second)
			if n, e := f.rdb.Publish(ctx, userChannel(f.users[i]), marker).Result(); e != nil || n < 1 {
				stop()
				t.Fatal("fixture marker failed", e)
			}
			var observed []string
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
					if json.Unmarshal([]byte(m.Payload), &event) != nil || event.ConversationID != 0 {
						stop()
						t.Fatalf("unexpected block event actor%d", i)
					}
					observed = append(observed, event.Type)
				case <-ctx.Done():
					stop()
					t.Fatal("fixture marker timeout")
				}
			}
			stop()
			if strings.Join(observed, ",") != strings.Join(want[i], ",") {
				t.Fatalf("actor%d events=%v want=%v", i, observed, want[i])
			}
		}
	}
	owner, target, unrelated := f.users[0], f.users[1], f.users[2]
	blockPath := fmt.Sprintf("/api/users/%d/block", target)
	cleanupSQL(t, "DELETE FROM call_revocations WHERE actor_user_id=$1 AND target_user_id=$2", owner, target)
	exec(t, "INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')", owner, target)
	exec(t, "INSERT INTO user_follows(follower_id,followed_id) VALUES($1,$2),($2,$1),($1,$3),($3,$1)", owner, target, unrelated)
	exec(t, "INSERT INTO user_follow_notifications(user_id,actor_id) VALUES($1,$2),($2,$1),($1,$3),($3,$1)", owner, target, unrelated)
	var contact trustedContact
	if json.Unmarshal(call(t, 0, http.MethodPut, invite, both, 201), &contact) != nil || contact.Version == 0 {
		t.Fatal("missing trusted consent")
	}
	events(t, map[int][]string{0: {"trusted-contact.updated"}, 1: {"trusted-contact.updated"}})
	call(t, 1, http.MethodPost, accept, fmt.Sprintf(`{"version":%d,"receiveSafety":true,"receiveEmergencyLocation":true}`, contact.Version), 200)
	events(t, map[int][]string{0: {"trusted-contact.updated"}, 1: {"trusted-contact.updated"}})
	call(t, 0, http.MethodPost, location, point, 201)
	var alert safetyAlertResult
	if json.Unmarshal(call(t, 0, http.MethodPost, "/api/chat/safety-alerts", `{"clientId":"block-recovery","kind":"help","shareLocation":true,"latitude":12.34,"longitude":56.78}`, 207), &alert) != nil || alert.ID == 0 || len(alert.Recipients) != 1 || !alert.Recipients[0].LocationShared {
		t.Fatal("missing safety alert")
	}
	events(t, map[int][]string{1: {"feed.notification.updated"}})
	alertPath := fmt.Sprintf("/api/chat/safety-alerts/%d", alert.ID)
	ownerLocation := call(t, 0, http.MethodGet, location, "", 200)
	peerLocation := call(t, 1, http.MethodGet, peer, "", 200)
	peerAlert := call(t, 1, http.MethodGet, alertPath, "", 200)
	ownerAlert := call(t, 0, http.MethodGet, alertPath, "", 200)
	ownerContacts := call(t, 0, http.MethodGet, contacts, "", 200)
	peerContacts := call(t, 1, http.MethodGet, contacts, "", 200)
	blockedBefore := call(t, 0, http.MethodGet, "/api/users/blocked", "", 200)
	call(t, 2, http.MethodGet, peer, "", 404)
	call(t, 2, http.MethodGet, alertPath, "", 404)
	snapshot := func(t *testing.T) string {
		t.Helper()
		var raw string
		if err := f.db.QueryRow(f.ctx, `SELECT jsonb_build_object(
		 'blocks',(SELECT COALESCE(jsonb_agg(to_jsonb(b) ORDER BY blocker_id,blocked_id),'[]') FROM user_blocks b WHERE blocker_id=ANY($1::bigint[]) AND blocked_id=ANY($1)),
		 'friends',(SELECT COALESCE(jsonb_agg(to_jsonb(f) ORDER BY user_low,user_high),'[]') FROM friend_connections f WHERE user_low=ANY($1) AND user_high=ANY($1)),
		 'follows',(SELECT COALESCE(jsonb_agg(to_jsonb(f) ORDER BY follower_id,followed_id),'[]') FROM user_follows f WHERE follower_id=ANY($1) AND followed_id=ANY($1)),
		 'notices',(SELECT COALESCE(jsonb_agg(to_jsonb(n) ORDER BY id),'[]') FROM user_follow_notifications n WHERE user_id=ANY($1) AND actor_id=ANY($1)),
		 'consent',(SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY owner_id,contact_id),'[]') FROM trusted_contacts c WHERE owner_id=ANY($1) AND contact_id=ANY($1)),
		 'locations',(SELECT COALESCE(jsonb_agg(to_jsonb(l) ORDER BY owner_id),'[]') FROM trusted_live_locations l WHERE owner_id=ANY($1)),
		 'revocations',(SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY id),'[]') FROM call_revocations r WHERE actor_user_id=ANY($1) AND target_user_id=ANY($1)),
		 'alerts',(SELECT COALESCE(jsonb_agg(to_jsonb(a) ORDER BY id),'[]') FROM safety_alerts a WHERE sender_id=ANY($1)),
		 'recipients',(SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY r.id),'[]') FROM safety_alert_recipients r JOIN safety_alerts a ON a.id=r.alert_id WHERE a.sender_id=ANY($1)))::text`, []int64{owner, target, unrelated}).Scan(&raw); err != nil {
			t.Fatal(err)
		}
		return raw
	}
	fault := func(t *testing.T, a, b int64) {
		t.Helper()
		ident := pgx.Identifier{fmt.Sprintf("block_recovery_%d", a)}.Sanitize()
		exec(t, "CREATE FUNCTION "+ident+"() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture block commit fault'; END $$")
		cleanupSQL(t, "DROP FUNCTION "+ident+"()")
		exec(t, fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER INSERT ON call_revocations DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.actor_user_id=%d AND NEW.target_user_id=%d AND NEW.reason='block') EXECUTE FUNCTION %s()", ident, a, b, ident))
		cleanupSQL(t, "DROP TRIGGER "+ident+" ON call_revocations")
	}
	before := snapshot(t)
	t.Run("accepted friendship and location rollback", func(t *testing.T) {
		fault(t, owner, target)
		call(t, 0, http.MethodPost, blockPath, "", 503)
		if snapshot(t) != before || !bytes.Equal(call(t, 0, http.MethodGet, location, "", 200), ownerLocation) || !bytes.Equal(call(t, 1, http.MethodGet, peer, "", 200), peerLocation) || !bytes.Equal(call(t, 1, http.MethodGet, alertPath, "", 200), peerAlert) || !bytes.Equal(call(t, 0, http.MethodGet, alertPath, "", 200), ownerAlert) || !bytes.Equal(call(t, 0, http.MethodGet, contacts, "", 200), ownerContacts) || !bytes.Equal(call(t, 1, http.MethodGet, contacts, "", 200), peerContacts) || !bytes.Equal(call(t, 0, http.MethodGet, "/api/users/blocked", "", 200), blockedBefore) {
			t.Fatal("failed block altered durable or visible state")
		}
		events(t, nil)
	})
	if t.Failed() {
		return
	}
	call(t, 0, http.MethodPost, blockPath, "", 200)
	events(t, map[int][]string{0: {"friend.updated", "privacy.updated"}, 1: {"friend.updated", "privacy.updated"}})
	f.count(t, 1, "SELECT count(*) FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", owner, target)
	f.count(t, 1, "SELECT count(*) FROM friend_connections WHERE user_low=LEAST($1::bigint,$2::bigint) AND user_high=GREATEST($1::bigint,$2::bigint) AND status='accepted'", owner, target)
	f.count(t, 0, "SELECT count(*) FROM user_follows WHERE (follower_id=$1 AND followed_id=$2) OR (follower_id=$2 AND followed_id=$1)", owner, target)
	f.count(t, 2, "SELECT count(*) FROM user_follow_notifications WHERE ((user_id=$1 AND actor_id=$2) OR (user_id=$2 AND actor_id=$1)) AND dismissed_at IS NOT NULL", owner, target)
	f.count(t, 2, "SELECT count(*) FROM user_follows WHERE (follower_id=$1 AND followed_id=$2) OR (follower_id=$2 AND followed_id=$1)", owner, unrelated)
	f.count(t, 2, "SELECT count(*) FROM user_follow_notifications WHERE ((user_id=$1 AND actor_id=$2) OR (user_id=$2 AND actor_id=$1)) AND dismissed_at IS NULL", owner, unrelated)
	f.count(t, 0, "SELECT count(*) FROM trusted_contacts WHERE owner_id=$1 AND contact_id=$2", owner, target)
	f.count(t, 0, "SELECT count(*) FROM trusted_live_locations WHERE owner_id=$1", owner)
	f.count(t, 1, "SELECT count(*) FROM call_revocations WHERE reason='block' AND actor_user_id=$1 AND target_user_id=$2 AND processed_at IS NULL", owner, target)
	f.count(t, 1, "SELECT count(*) FROM safety_alerts WHERE id=$1 AND sender_id=$2", alert.ID, owner)
	f.count(t, 1, "SELECT count(*) FROM safety_alert_recipients WHERE alert_id=$1 AND user_id=$2", alert.ID, target)
	call(t, 1, http.MethodGet, peer, "", 404)
	call(t, 1, http.MethodGet, alertPath, "", 404)
	// The sender retains the alert record; only recipient authorization changes.
	call(t, 0, http.MethodGet, alertPath, "", 200)
	call(t, 0, http.MethodDelete, blockPath, "", 200)
	events(t, map[int][]string{0: {"privacy.updated"}, 1: {"privacy.updated"}})
	call(t, 1, http.MethodGet, peer, "", 404)
	call(t, 1, http.MethodGet, alertPath, "", 404)
	f.count(t, 0, "SELECT count(*) FROM trusted_contacts WHERE owner_id=$1 AND contact_id=$2", owner, target)
	f.count(t, 0, "SELECT count(*) FROM user_follows WHERE (follower_id=$1 AND followed_id=$2) OR (follower_id=$2 AND followed_id=$1)", owner, target)
	// A separate pair starts pending: rollback must not cancel the invitation.
	pendingTarget := fmt.Sprintf("/api/users/%d/block", unrelated)
	cleanupSQL(t, "DELETE FROM call_revocations WHERE actor_user_id=$1 AND target_user_id=$2", owner, unrelated)
	exec(t, "INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'pending')", owner, unrelated)
	pending := snapshot(t)
	t.Run("pending invitation rollback", func(t *testing.T) {
		fault(t, owner, unrelated)
		call(t, 0, http.MethodPost, pendingTarget, "", 503)
		if snapshot(t) != pending {
			t.Fatal("failed block canceled pending invitation")
		}
		events(t, nil)
	})
	if t.Failed() {
		return
	}
	call(t, 0, http.MethodPost, pendingTarget, "", 200)
	events(t, map[int][]string{0: {"friend.updated", "privacy.updated"}, 2: {"friend.updated", "privacy.updated"}})
	f.count(t, 0, "SELECT count(*) FROM friend_connections WHERE user_low=LEAST($1::bigint,$2::bigint) AND user_high=GREATEST($1::bigint,$2::bigint)", owner, unrelated)
	call(t, 0, http.MethodDelete, pendingTarget, "", 200)
	events(t, map[int][]string{0: {"privacy.updated"}, 2: {"privacy.updated"}})
	f.count(t, 0, "SELECT count(*) FROM friend_connections WHERE user_low=LEAST($1::bigint,$2::bigint) AND user_high=GREATEST($1::bigint,$2::bigint)", owner, unrelated)
}
