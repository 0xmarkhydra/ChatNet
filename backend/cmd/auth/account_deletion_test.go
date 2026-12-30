package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/ratelimit"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"golang.org/x/crypto/bcrypt"
)

// Snapshot observed from a disposable migrated database. These are PostgreSQL
// FK actions, deliberately not a retention/destruction policy. Any new or
// changed reference must extend the review before implementing final deletion.
var accountDeletionFKInventory = map[string]string{
	"account_data_exports.user_id":           "c",
	"account_deletion_requests.user_id":      "c",
	"activity_notifications.actor_id":        "c",
	"activity_notifications.user_id":         "c",
	"auth_sessions.user_id":                  "c",
	"call_participants.user_id":              "c",
	"call_sessions.created_by":               "c",
	"chat_quick_replies.user_id":             "c",
	"comment_likes.user_id":                  "c",
	"comments.user_id":                       "c",
	"conversation_categories.user_id":        "c",
	"conversation_category_defaults.user_id": "c",
	"conversation_members.user_id":           "c",
	"conversations.created_by":               "n",
	"conversations.saved_owner_id":           "c",
	"e2ee_devices.user_id":                   "c",
	"e2ee_key_packages.claimed_by":           "n",
	"e2ee_mls_events.sender_user_id":         "c",
	"feed_create_receipts.user_id":           "c",
	"feed_moderators.user_id":                "c",
	"feed_reports.reporter_id":               "c",
	"feed_reports.reviewed_by":               "n",
	"friend_connections.requested_by":        "c",
	"friend_connections.user_high":           "c",
	"friend_connections.user_low":            "c",
	"friend_contact_metadata.contact_id":     "c",
	"friend_contact_metadata.owner_id":       "c",
	"friend_request_events.recipient_id":     "c",
	"friend_request_events.sender_id":        "c",
	"group_activities.creator_id":            "n",
	"group_activities.pinned_by":             "n",
	"group_activity_events.actor_id":         "n",
	"group_activity_votes.user_id":           "c",
	"group_admin_audit.actor_id":             "n",
	"group_admin_audit.target_user_id":       "n",
	"group_channels.created_by":              "n",
	"group_invite_links.created_by":          "n",
	"group_join_requests.reviewed_by":        "n",
	"group_join_requests.user_id":            "c",
	"market_cart_items.buyer_id":             "c",
	"market_orders.buyer_id":                 "c",
	"market_orders.seller_id":                "a",
	"market_products.seller_id":              "c",
	"message_pins.pinned_by":                 "n",
	"message_reactions.user_id":              "c",
	"message_reports.reported_user_id":       "n",
	"message_reports.reporter_id":            "c",
	"message_reports.reviewed_by":            "n",
	"messages.user_id":                       "c",
	"notification_preferences.user_id":       "c",
	"place_feedback.reviewed_by":             "n",
	"place_feedback.user_id":                 "c",
	"post_likes.user_id":                     "c",
	"post_mentions.user_id":                  "c",
	"posts.user_id":                          "c",
	"profile_notes.user_id":                  "c",
	"push_subscriptions.user_id":             "c",
	"safety_alert_recipients.user_id":        "c",
	"safety_alerts.sender_id":                "c",
	"saved_collections.user_id":              "c",
	"saved_places.user_id":                   "c",
	"saved_posts.user_id":                    "c",
	"event_invitees.user_id":                 "c",
	"social_event_rsvps.user_id":             "c",
	"social_events.creator_id":               "c",
	"stories.user_id":                        "c",
	"story_likes.user_id":                    "c",
	"story_views.user_id":                    "c",
	"topic_merge_audit.actor_id":             "n",
	"topic_onboarding.user_id":               "c",
	"topic_preferences.user_id":              "c",
	"travel_collections.user_id":             "c",
	"travel_hub_answers.user_id":             "c",
	"travel_hub_entries.owner_id":            "c",
	"travel_hub_members.user_id":             "c",
	"travel_import_receipts.user_id":         "c",
	"travel_local_preferences.user_id":       "c",
	"travel_journal_notes.user_id":           "c",
	"travel_memories.user_id":                "c",
	"travel_notifications.user_id":           "c",
	"travel_notifications.actor_id":          "c",
	"travel_passport_settings.user_id":       "c",
	"travel_trip_members.member_id":          "c",
	"travel_trips.user_id":                   "c",
	"travel_wishes.user_id":                  "c",
	"trusted_contacts.contact_id":            "c",
	"trusted_contacts.owner_id":              "c",
	"two_factor_login_tickets.user_id":       "c",
	"user_blocks.blocked_id":                 "c",
	"user_blocks.blocker_id":                 "c",
	"user_chat_locks.user_id":                "c",
	"user_follow_notifications.actor_id":     "c",
	"user_follow_notifications.user_id":      "c",
	"user_follows.followed_id":               "c",
	"user_follows.follower_id":               "c",
	"user_preferences.user_id":               "c",
	"user_reports.reported_id":               "c",
	"user_reports.reporter_id":               "c",
	"user_sticker_favorites.user_id":         "c",
	"user_two_factor.user_id":                "c",

	"account_security_events.user_id":           "c",
	"market_product_reports.reporter_id":        "c",
	"market_product_reports.reported_seller_id": "n",
	"market_product_reports.reviewed_by":        "n",

	// Observed actions from the current migrated schema, not authorization
	// to delete or anonymize these rows before the retention policy is approved.
	"call_translation_settings.user_id":      "c",
	"moderation_decisions.appeal_reviewer":   "n",
	"moderation_decisions.author_id":         "c",
	"moderation_decisions.moderator_id":      "n",
	"place_reviews.user_id":                  "c",
	"post_views.viewer_id":                   "c",
	"saved_custom_places.user_id":            "c",
	"scheduled_messages.user_id":             "c",
	"social_event_notifications.user_id":     "c",
	"story_hidden_viewers.owner_id":          "c",
	"story_hidden_viewers.viewer_id":         "c",
	"translation_history.user_id":            "c",
	"translation_history_settings.user_id":   "c",
	"travel_documents.creator_id":            "c",
	"travel_hub_answers.user_id":             "c",
	"travel_hub_entries.owner_id":            "c",
	"travel_hub_members.user_id":             "c",
	"travel_local_preferences.user_id":       "c",
	"travel_next_poll_votes.voter_id":        "c",
	"travel_next_polls.user_id":              "c",
	"travel_packing_items.user_id":           "c",
	"travel_trip_join_requests.requester_id": "c",
	"travel_trip_stages.updated_by":          "n",
	"trusted_live_locations.owner_id":        "c",
}

func TestAccountDeletionDraftIntegration(t *testing.T) {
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
	// The chat service creates its queue separately from the shared schema.
	if err = database.MigrateScheduledMessages(ctx, db); err != nil {
		t.Fatal(err)
	}
	rows, err := db.Query(ctx, accountDeletionFKQuery)
	if err != nil {
		t.Fatal(err)
	}
	actual := map[string]string{}
	for rows.Next() {
		var column, action string
		if err = rows.Scan(&column, &action); err != nil {
			rows.Close()
			t.Fatal(err)
		}
		actual[column] = action
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		t.Fatal(err)
	}
	for k, v := range actual {
		if accountDeletionFKInventory[k] != v {
			t.Errorf("new or changed user reference: %s (%s)", k, v)
		}
	}
	for k, v := range accountDeletionFKInventory {
		if actual[k] != v {
			t.Errorf("stale user reference: %s (%s)", k, v)
		}
	}
	if t.Failed() {
		t.FailNow()
	}
	if actual["market_orders.seller_id"] != "a" || actual["market_products.seller_id"] != "c" || actual["messages.user_id"] != "c" {
		t.Fatal("retention review assumptions changed")
	}
	t.Logf("user FK inventory: %d columns", len(actual))
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	const pw = "fixture-deletion-password"
	hash, err := bcrypt.GenerateFromPassword([]byte(pw), bcrypt.MinCost)
	if err != nil {
		t.Fatal(err)
	}
	var users [2]int64
	var names [2]string
	var tokens [2]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range users {
		names[i] = fmt.Sprintf("delete_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,$3,$2) RETURNING id", names[i]+"@example.invalid", names[i], string(hash)).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", users[i])
		var sid string
		if err = db.QueryRow(ctx, "INSERT INTO auth_sessions(token_hash,user_id,expires_at) VALUES($1,$2,NOW()+INTERVAL '1 hour') RETURNING session_id::text", names[i]+"-session", users[i]).Scan(&sid); err != nil {
			t.Fatal(err)
		}
		tokens[i], err = authx.Sign("deletion-test", users[i], names[i], names[i], sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at) VALUES($1,$2,NOW()+INTERVAL '1 hour')", names[0]+"-second", users[0])
	var group, product, order int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','fixture',$1) RETURNING id", users[0]).Scan(&group); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", group)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner'),($1,$3,'admin')", group, users[0], users[1])
	if err = db.QueryRow(ctx, "INSERT INTO market_products(seller_id,title,price_amount,price_unit,stock) VALUES($1,'fixture',10,'VND',1) RETURNING id", users[0]).Scan(&product); err != nil {
		t.Fatal(err)
	}
	if err = db.QueryRow(ctx, "INSERT INTO market_orders(buyer_id,seller_id,idempotency_key,amount_total,price_unit) VALUES($1,$2,'fixture',10,'VND') RETURNING id", users[1], users[0]).Scan(&order); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM market_orders WHERE id=$1", order)
	exec("INSERT INTO market_order_items(order_id,product_id,title,unit_price,quantity) VALUES($1,$2,'fixture',10,1)", order, product)
	var notices atomic.Int64
	mail := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		notices.Add(1)
		raw, _ := io.ReadAll(r.Body)
		if !bytes.Contains(raw, []byte("Scheduled for")) || r.Header.Get("Idempotency-Key") == "" || bytes.Contains(raw, []byte(pw)) {
			t.Error("unsafe deletion notice")
		}
		w.WriteHeader(200)
	}))
	defer mail.Close()
	s := &server{db: db, redis: rdb, limiter: ratelimit.Limiter{Redis: rdb}, jwtSecret: "deletion-test", totpKey: bytes.Repeat([]byte{6}, 32), resendKey: "fixture", emailFrom: "fixture@example.invalid", resendBase: mail.URL}
	plain, _, err := newTwoFactorSecret()
	if err != nil {
		t.Fatal(err)
	}
	encrypted, err := encryptTwoFactorSecret(s.totpKey, plain, users[0])
	if err != nil {
		t.Fatal(err)
	}
	exec("INSERT INTO user_two_factor(user_id,secret_encrypted,enabled) VALUES($1,$2,TRUE)", users[0], encrypted)
	mux := http.NewServeMux()
	s.registerAccountDeletion(mux)
	stamp := uint64(time.Now().UnixNano())
	fixtureIP := fmt.Sprintf("[2001:db8:%x:%x:%x:%x::1]:1234", (stamp>>48)&0xffff, (stamp>>32)&0xffff, (stamp>>16)&0xffff, stamp&0xffff)
	ip := clientIP(&http.Request{RemoteAddr: fixtureIP}, nil)
	start := time.Now().Unix() / 600
	rateKeys := func(end int64) []string {
		var keys []string
		for b := start; b <= end; b++ {
			for _, scope := range []string{"delete-account-ip", "cancel-deletion-ip"} {
				keys = append(keys, fmt.Sprintf("chatnet:rate:%s:%d:%s", scope, b, ip))
			}
			for i, uid := range users {
				for _, scope := range []string{"delete-account", "2fa-account"} {
					keys = append(keys, fmt.Sprintf("chatnet:rate:%s:%d:%d", scope, b, uid))
				}
				for _, identifier := range []string{names[i], names[i] + "@example.invalid"} {
					keys = append(keys, fmt.Sprintf("chatnet:rate:cancel-deletion-identifier:%d:%s", b, identifier))
				}
			}
		}
		return keys
	}
	if n, e := rdb.Exists(ctx, rateKeys(start)...).Result(); e != nil || n != 0 {
		t.Fatal("deletion fixture rate keys occupied", e)
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		keys := rateKeys(time.Now().Unix() / 600)
		if err := rdb.Del(cleanup, keys...).Err(); err != nil {
			t.Error(err)
			return
		}
		if n, err := rdb.Exists(cleanup, keys...).Result(); err != nil || n != 0 {
			t.Error("deletion fixture rate keys remain", err)
		}
	}()
	call := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.RemoteAddr = fixtureIP
		if actor >= 0 {
			r.Header.Set("Authorization", "Bearer "+tokens[actor])
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s %s: %d want %d %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	base := "/api/auth/account-deletion"
	call(0, "POST", base, `{"password":"wrong"}`, 401)
	call(0, "POST", base, fmt.Sprintf(`{"password":%q}`, pw), 401)
	step := time.Now().Unix() / 30
	body := fmt.Sprintf(`{"password":%q,"twoFactorCode":%q}`, pw, totpCode(plain, step, 6))
	call(0, "POST", base, body, 409)
	exec("UPDATE conversation_members SET role=CASE WHEN user_id=$2 THEN 'admin' ELSE 'owner' END WHERE conversation_id=$1", group, users[0])
	// This remains a draft handler mounted only in this test; no account is deleted.
	exec("INSERT INTO two_factor_login_tickets(token_hash,user_id,expires_at) VALUES($1,$2,NOW()+interval '5 minutes')", names[0]+"-fixture-ticket", users[0])
	sessionRows, err := db.Query(ctx, "SELECT session_id::text FROM auth_sessions WHERE user_id=$1 ORDER BY session_id", users[0])
	if err != nil {
		t.Fatal(err)
	}
	var ownSessions []string
	for sessionRows.Next() {
		var sid string
		if err := sessionRows.Scan(&sid); err != nil {
			sessionRows.Close()
			t.Fatal(err)
		}
		ownSessions = append(ownSessions, sid)
	}
	err = sessionRows.Err()
	sessionRows.Close()
	if err != nil || len(ownSessions) != 2 {
		t.Fatal("fixture sessions", err)
	}
	var cacheKeys, revokedKeys []string
	for _, sid := range ownSessions {
		cacheKeys = append(cacheKeys, fmt.Sprintf("chatnet:auth:session:active:%d:%s", users[0], sid))
		revokedKeys = append(revokedKeys, fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", users[0], sid))
		active, err := authx.SessionActiveCached(ctx, db, rdb, &authx.Claims{UserID: users[0], SessionID: sid})
		if err != nil || !active {
			t.Fatal("could not prime fixture session cache")
		}
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		keys := append(cacheKeys, revokedKeys...)
		if err := rdb.Del(cleanup, keys...).Err(); err != nil {
			t.Error(err)
			return
		}
		if n, err := rdb.Exists(cleanup, keys...).Result(); err != nil || n != 0 {
			t.Error("deletion fixture session keys remain", err)
		}
	}()
	snapshot := func() string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
			'factor',(SELECT to_jsonb(f) FROM user_two_factor f WHERE user_id=$1),
			'requests',(SELECT COALESCE(jsonb_agg(to_jsonb(d) ORDER BY id),'[]') FROM account_deletion_requests d WHERE user_id=$1),
			'sessions',(SELECT COALESCE(jsonb_agg(to_jsonb(s) ORDER BY token_hash),'[]') FROM auth_sessions s WHERE user_id IN ($1,$2)),
			'tickets',(SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY token_hash),'[]') FROM two_factor_login_tickets t WHERE user_id=$1),
			'group',(SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY user_id),'[]') FROM conversation_members m WHERE conversation_id=$3),
			'product',(SELECT to_jsonb(p) FROM market_products p WHERE id=$4),
			'order',(SELECT to_jsonb(o) FROM market_orders o WHERE id=$5),
			'items',(SELECT COALESCE(jsonb_agg(to_jsonb(i) ORDER BY product_id),'[]') FROM market_order_items i WHERE order_id=$5))::text`, users[0], users[1], group, product, order).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	fault := func(table, operation, predicate string, attempt func() []byte) {
		t.Helper()
		before, priorNotices := snapshot(), notices.Load()
		name := fmt.Sprintf("deletion_commit_fixture_%d", users[0])
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture deletion commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", name, operation, table, predicate, name))
		defer exec("DROP TRIGGER " + name + " ON " + table)
		var failed map[string]any
		if err := json.Unmarshal(attempt(), &failed); err != nil || failed["status"] != nil || failed["deleteAfter"] != nil || failed["token"] != nil {
			t.Fatal("failed commit reported successful grace period or credentials")
		}
		if snapshot() != before || notices.Load() != priorNotices {
			t.Fatal("failed draft deletion changed durable state or sent a notice")
		}
	}
	if !t.Run("request commit failure keeps proof and sessions", func(t *testing.T) {
		fault("auth_sessions", "DELETE", fmt.Sprintf("OLD.user_id=%d", users[0]), func() []byte {
			return call(0, "POST", base, body, 503)
		})
		if n, err := rdb.Exists(ctx, revokedKeys...).Result(); err != nil || n != 0 {
			t.Fatal("failed request revoked session cache")
		}
		for _, sid := range ownSessions {
			active, err := authx.SessionActiveCached(ctx, db, rdb, &authx.Claims{UserID: users[0], SessionID: sid})
			if err != nil || !active {
				t.Fatal("failed request invalidated session")
			}
		}
	}) {
		return
	}
	var result struct {
		ID                  int64
		Status, EmailStatus string
		DeleteAfter         time.Time
	}
	if err = json.Unmarshal(call(0, "POST", base, body, 202), &result); err != nil || result.Status != "pending" || result.EmailStatus != "sent" || time.Until(result.DeleteAfter) < 29*24*time.Hour {
		t.Fatal(result, err)
	}
	var count int
	if err = db.QueryRow(ctx, "SELECT count(*) FROM auth_sessions WHERE user_id=$1", users[0]).Scan(&count); err != nil || count != 0 {
		t.Fatal("sessions not revoked", count, err)
	}
	if notices.Load() != 1 {
		t.Fatal("missing notice")
	}
	if n, err := rdb.Exists(ctx, revokedKeys...).Result(); err != nil || n != 2 {
		t.Fatal("successful retry did not revoke both sessions")
	}
	if n, err := rdb.Exists(ctx, cacheKeys...).Result(); err != nil || n != 0 {
		t.Fatal("successful retry retained active cache entries")
	}
	if err = db.QueryRow(ctx, "SELECT count(*) FROM two_factor_login_tickets WHERE user_id=$1", users[0]).Scan(&count); err != nil || count != 0 {
		t.Fatal("successful retry did not remove login tickets", err)
	}

	deadline, err := s.pendingAccountDeletion(ctx, users[0])
	if err != nil || deadline == nil {
		t.Fatal("missing pending prompt state")
	}
	// The seller's order must not be removed during the grace period.
	if err = db.QueryRow(ctx, "SELECT count(*) FROM market_orders WHERE id=$1 AND seller_id=$2", order, users[0]).Scan(&count); err != nil || count != 1 {
		t.Fatal("order altered during grace", err)
	}
	exec("UPDATE account_deletion_requests SET requested_at=NOW()-INTERVAL '29 days',delete_after=NOW()+INTERVAL '1 day' WHERE id=$1", result.ID)
	call(-1, "POST", base+"/cancel", fmt.Sprintf(`{"identifier":%q,"password":%q,"twoFactorCode":%q}`, names[0], "wrong", totpCode(plain, step+1, 6)), 401)
	cancelBody := fmt.Sprintf(`{"identifier":%q,"password":%q,"twoFactorCode":%q}`, names[0], pw, totpCode(plain, step+1, 6))
	if !t.Run("cancel commit failure preserves pending grace", func(t *testing.T) {
		fault("account_deletion_requests", "UPDATE", fmt.Sprintf("NEW.user_id=%d AND NEW.cancelled_at IS NOT NULL", users[0]), func() []byte {
			return call(-1, "POST", base+"/cancel", cancelBody, 503)
		})
		pending, err := s.pendingAccountDeletion(ctx, users[0])
		if err != nil || pending == nil {
			t.Fatal("failed cancellation removed pending grace")
		}
	}) {
		return
	}
	call(-1, "POST", base+"/cancel", cancelBody, 200)
	deadline, err = s.pendingAccountDeletion(ctx, users[0])
	if err != nil || deadline != nil {
		t.Fatal("cancellation not recorded", err)
	}
	if err = db.QueryRow(ctx, "SELECT count(*) FROM auth_sessions WHERE user_id=$1", users[0]).Scan(&count); err != nil || count != 0 {
		t.Fatal("cancel restored session", err)
	}
	exec("INSERT INTO account_deletion_requests(user_id,requested_at,delete_after) VALUES($1,NOW()-INTERVAL '31 days',NOW()-INTERVAL '1 day')", users[1])
	call(-1, "POST", base+"/cancel", fmt.Sprintf(`{"identifier":%q,"password":%q}`, names[1], pw), 409)
	t.Run("two cancellation proofs contend for one pending request", func(t *testing.T) {
		// Keep the draft request workflow isolated; no worker or deletion is
		// needed to test two valid proofs competing for the same grace period.
		codes, hashes, err := newRecoveryCodes()
		if err != nil {
			t.Fatal(err)
		}
		exec("UPDATE user_two_factor SET recovery_hashes=$2 WHERE user_id=$1", users[0], hashes)
		var pendingID int64
		if err := db.QueryRow(ctx, "INSERT INTO account_deletion_requests(user_id) VALUES($1) RETURNING id", users[0]).Scan(&pendingID); err != nil {
			t.Fatal(err)
		}
		var before map[string]json.RawMessage
		if err := json.Unmarshal([]byte(snapshot()), &before); err != nil {
			t.Fatal(err)
		}
		var stepBefore int64
		if err := db.QueryRow(ctx, "SELECT last_totp_step FROM user_two_factor WHERE user_id=$1", users[0]).Scan(&stepBefore); err != nil {
			t.Fatal(err)
		}
		priorNotices := notices.Load()
		identifiers := [2]string{names[0], names[0] + "@example.invalid"}
		wait, stop := context.WithTimeout(ctx, 10*time.Second)
		defer stop()
		holder, err := db.Begin(wait)
		if err != nil {
			t.Fatal(err)
		}
		defer holder.Rollback(context.Background())
		var uid int64
		if err := holder.QueryRow(wait, "SELECT id FROM users WHERE id=$1 FOR UPDATE", users[0]).Scan(&uid); err != nil || uid != users[0] {
			t.Fatal("cannot hold exact account lock", err)
		}
		var pid int
		if err := holder.QueryRow(wait, "SELECT pg_backend_pid()").Scan(&pid); err != nil {
			t.Fatal(err)
		}
		type result struct {
			index int
			w     *httptest.ResponseRecorder
		}
		results := make(chan result, 2)
		for i := range identifiers {
			go func(i int) {
				payload := fmt.Sprintf(`{"identifier":%q,"password":%q,"twoFactorCode":%q}`, identifiers[i], pw, codes[i])
				r := httptest.NewRequest("POST", base+"/cancel", strings.NewReader(payload)).WithContext(wait)
				r.RemoteAddr = fixtureIP
				w := httptest.NewRecorder()
				mux.ServeHTTP(w, r)
				results <- result{i, w}
			}(i)
		}
		observed := false
		for wait.Err() == nil {
			var count, direct int
			err = db.QueryRow(wait, `SELECT count(*),count(*) FILTER(WHERE $1::int=ANY(pg_blocking_pids(pid)))
				FROM pg_stat_activity WHERE datname=current_database() AND wait_event_type='Lock'
				AND query LIKE '%FROM users WHERE id=$1 FOR UPDATE%'`, pid).Scan(&count, &direct)
			if err != nil {
				break
			}
			if count >= 2 && direct >= 1 {
				observed = true
				break
			}
			time.Sleep(5 * time.Millisecond)
		}
		if observed && err == nil {
			err = holder.Commit(wait)
		} else {
			_ = holder.Rollback(context.Background())
		}
		var replies [2]*httptest.ResponseRecorder
		for range replies {
			select {
			case res := <-results:
				replies[res.index] = res.w
			case <-wait.Done():
				t.Fatal("cancellations did not finish")
			}
		}
		if !observed || err != nil {
			t.Fatal("could not establish both real account-lock waits", err)
		}
		winner := -1
		for i, w := range replies {
			var response struct {
				ID                          int64
				Status, Token, RefreshToken string
			}
			if json.Unmarshal(w.Body.Bytes(), &response) != nil || response.Token != "" || response.RefreshToken != "" || w.Header().Get("Cache-Control") != "no-store" {
				t.Fatal("cancellation exposed credentials or invalid response")
			}
			switch w.Code {
			case 200:
				if winner != -1 || response.ID != pendingID || response.Status != "cancelled" {
					t.Fatal("duplicate or wrong cancellation")
				}
				winner = i
			case 409:
				if response.Status != "" {
					t.Fatal("conflict reported successful cancellation")
				}
			default:
				t.Fatal("unexpected cancellation status", w.Code)
			}
		}
		if winner < 0 {
			t.Fatal("no cancellation succeeded")
		}
		consumed := twoFactorHash("recovery", codes[winner])
		want := slices.DeleteFunc(slices.Clone(hashes), func(v string) bool { return v == consumed })
		var afterHashes []string
		var stepAfter int64
		if err := db.QueryRow(ctx, "SELECT recovery_hashes,last_totp_step FROM user_two_factor WHERE user_id=$1", users[0]).Scan(&afterHashes, &stepAfter); err != nil || len(want) != len(hashes)-1 || !slices.Equal(want, afterHashes) || stepAfter != stepBefore {
			t.Fatal("losing recovery proof consumed or TOTP changed", err)
		}
		var cancelled, pending int
		if err := db.QueryRow(ctx, "SELECT count(*) FILTER(WHERE cancelled_at IS NOT NULL AND id=$2),count(*) FILTER(WHERE cancelled_at IS NULL) FROM account_deletion_requests WHERE user_id=$1", users[0], pendingID).Scan(&cancelled, &pending); err != nil || cancelled != 1 || pending != 0 {
			t.Fatal("grace state inconsistent", err)
		}
		if notices.Load() != priorNotices {
			t.Fatal("cancellation sent duplicate notice")
		}
		var after map[string]json.RawMessage
		if err := json.Unmarshal([]byte(snapshot()), &after); err != nil {
			t.Fatal(err)
		}
		for _, k := range []string{"sessions", "tickets", "group", "product", "order", "items"} {
			if !bytes.Equal(before[k], after[k]) {
				t.Fatal("cancellation changed unrelated durable state", k)
			}
		}
	})
}
