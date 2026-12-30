package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestStandardSafetyScenarioIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("requires isolated PostgreSQL and Redis")
	}
	var fixture struct {
		Version  int
		Actors   []string
		Contacts []struct {
			Role                                                         string
			RequestSafety, RequestLocation, AcceptSafety, AcceptLocation bool
		}
		Points []locationPoint
		Alerts []safetyAlertInput
	}
	raw, err := os.ReadFile("testdata/standard-safety-v1/scenario.json")
	if err != nil || json.Unmarshal(raw, &fixture) != nil || fixture.Version != 1 || len(fixture.Actors) != 6 || len(fixture.Contacts) != 3 || len(fixture.Points) != 2 || len(fixture.Alerts) != 4 {
		t.Fatal("invalid safety manifest")
	}
	for _, p := range fixture.Points {
		if !p.valid() {
			t.Fatal("invalid synthetic point")
		}
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer func() { db.Close(); rdb.Close() }()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	if err := rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	secret := uuid.NewString()
	newServer := func() *server {
		return &server{db: db, redis: rdb, jwtSecret: secret}
	}
	s := newServer()
	mux := s.routes()
	type actor struct {
		id                int64
		name, sid, access string
	}
	actors := map[string]actor{}
	var ids []int64
	var sessionKeys []string
	defer func() {
		cleanup, done := context.WithTimeout(context.Background(), 5*time.Second)
		defer done()
		if len(sessionKeys) > 0 {
			if err := rdb.Del(cleanup, sessionKeys...).Err(); err != nil {
				t.Error("synthetic safety session key cleanup failed")
			}
		}
	}()
	defer func() {
		if _, err := db.Exec(context.Background(), "DELETE FROM call_revocations WHERE actor_user_id=ANY($1::bigint[]) AND target_user_id=ANY($1::bigint[])", ids); err != nil {
			t.Error("synthetic revocation cleanup failed")
		}
		if _, err := db.Exec(context.Background(), "DELETE FROM users WHERE id=ANY($1::bigint[])", ids); err != nil {
			t.Error("synthetic account cleanup failed")
		}
	}()
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	session := func(a actor) actor {
		t.Helper()
		a.sid = uuid.NewString()
		for _, state := range []string{"active", "revoked"} {
			sessionKeys = append(sessionKeys, fmt.Sprintf("chatnet:auth:session:%s:%d:%s", state, a.id, a.sid))
		}
		exec("INSERT INTO auth_sessions(session_id,user_id,token_hash,expires_at) VALUES($1,$2,$3,NOW()+INTERVAL '1 hour')", a.sid, a.id, uuid.NewString())
		var err error
		a.access, err = authx.Sign(secret, a.id, a.name, a.name, a.sid)
		if err != nil {
			t.Fatal("synthetic session issuance failed")
		}
		return a
	}
	for i, role := range fixture.Actors {
		a := actor{name: fmt.Sprintf("qa_safety_%d_%d", time.Now().UnixNano(), i)}
		if err := db.QueryRow(ctx, "INSERT INTO users(email,username,display_name,password_hash) VALUES($1,$2,$2,'!') RETURNING id", a.name+"@example.invalid", a.name).Scan(&a.id); err != nil {
			t.Fatal(err)
		}
		ids = append(ids, a.id)
		actors[role] = session(a)
	}
	owner := actors["owner"]
	actors["owner-other-device"] = session(owner)
	for _, role := range fixture.Actors[1:] {
		low, high := orderedUserPair(owner.id, actors[role].id)
		exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES($1,$2,$3,'accepted')", low, high, owner.id)
	}
	channelRoles := map[string]string{}
	var channels []string
	for _, role := range fixture.Actors {
		ch := authx.UserChannel(actors[role].id)
		channelRoles[ch] = role
		channels = append(channels, ch)
	}
	sub := rdb.Subscribe(ctx, channels...)
	defer sub.Close()
	for range channels {
		if _, err := sub.Receive(ctx); err != nil {
			t.Fatal(err)
		}
	}
	msgs := sub.Channel()
	observations := 0
	// A same-server Redis barrier makes absence/duplication measurable without
	// depending on a sleep. Different event types can legitimately share a request.
	events := func(want map[string][]string) {
		t.Helper()
		marker := uuid.NewString()
		if err := rdb.Publish(ctx, channels[0], marker).Err(); err != nil {
			t.Fatal(err)
		}
		expected := map[string]bool{}
		for kind, roles := range want {
			for _, role := range roles {
				expected[kind+":"+role] = true
			}
		}
		seen := map[string]bool{}
		for {
			select {
			case <-ctx.Done():
				t.Fatal("Redis event barrier timed out")
			case m := <-msgs:
				if m == nil {
					t.Fatal("Redis subscription closed")
				}
				if m.Payload == marker {
					if len(seen) != len(expected) {
						t.Fatalf("event recipients=%d want=%d", len(seen), len(expected))
					}
					observations += len(fixture.Actors)
					return
				}
				var e struct{ Type string }
				if json.Unmarshal([]byte(m.Payload), &e) != nil {
					t.Fatal("invalid realtime event")
				}
				k := e.Type + ":" + channelRoles[m.Channel]
				if !expected[k] || seen[k] || strings.Contains(m.Payload, "latitude") || strings.Contains(m.Payload, "longitude") || strings.Contains(m.Payload, "coordinates") {
					t.Fatalf("unexpected or private realtime event %s", k)
				}
				seen[k] = true
			}
		}
	}
	contactEvents := func(role string) { events(map[string][]string{"trusted-contact.updated": {"owner", role}}) }
	checks := 0
	request := func(role, method, path string, body any, want int) []byte {
		t.Helper()
		var b []byte
		if body != nil {
			var err error
			b, err = json.Marshal(body)
			if err != nil {
				t.Fatal("invalid fixture request")
			}
		}
		r := httptest.NewRequest(method, path, bytes.NewReader(b)).WithContext(ctx)
		if role != "" {
			r.Header.Set("Authorization", "Bearer "+actors[role].access)
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		checks++
		if w.Code != want {
			t.Fatalf("%s %s role=%s status=%d want=%d", method, path, role, w.Code, want)
		}
		if (want == 200 || want == 201 || want == 207) && strings.Contains(path, "/api/chat/") && w.Header().Get("Cache-Control") != "no-store" {
			t.Fatal("safety response cacheable")
		}
		return w.Body.Bytes()
	}
	decode := func(raw []byte, target any) {
		t.Helper()
		if json.Unmarshal(raw, target) != nil {
			t.Fatal("invalid safety response JSON")
		}
	}
	path := func(role, suffix string) string {
		return fmt.Sprintf("/api/users/%d/trusted-contact%s", actors[role].id, suffix)
	}
	permissions := func(safety, location bool, version int64) map[string]any {
		b := map[string]any{"receiveSafety": safety, "receiveEmergencyLocation": location}
		if version > 0 {
			b["version"] = version
		}
		return b
	}
	invite := func(role string, safety, loc bool, want int) trustedContact {
		t.Helper()
		var c trustedContact
		b := request("owner", "PUT", path(role, ""), permissions(safety, loc, 0), want)
		if want == 200 || want == 201 {
			decode(b, &c)
		}
		return c
	}
	accept := func(role string, v int64, safety, loc bool, want int) trustedContact {
		t.Helper()
		var c trustedContact
		b := request(role, "POST", path("owner", "/accept"), permissions(safety, loc, v), want)
		if want == 200 {
			decode(b, &c)
			if c.Version != v || c.Status != "accepted" || c.ReceiveSafety != safety || c.ReceiveEmergencyLocation != loc {
				t.Fatal("consent state mismatch")
			}
		}
		return c
	}
	const alertsPath = "/api/chat/safety-alerts"
	const locationPath = "/api/chat/trusted-location"
	ownerLocation := fmt.Sprintf("%s/%d", locationPath, owner.id)
	alertPath := func(id int64) string { return fmt.Sprintf("%s/%d", alertsPath, id) }
	input := func(i int) safetyAlertInput {
		a := fixture.Alerts[i]
		if a.ShareLocation {
			a.locationPoint = fixture.Points[0]
		}
		return a
	}
	post := func(i, want int) safetyAlertResult {
		t.Helper()
		var v safetyAlertResult
		decode(request("owner", "POST", alertsPath, input(i), want), &v)
		return v
	}
	recipientSet := func(v safetyAlertResult, expected map[string]bool) {
		t.Helper()
		if v.ID <= 0 || v.Status != "partial" || len(v.Recipients) != len(expected) {
			t.Fatal("safety recipient cardinality/status mismatch")
		}
		seen := map[int64]bool{}
		for _, r := range v.Recipients {
			found := false
			for role, loc := range expected {
				if actors[role].id == r.UserID {
					found = true
					if r.LocationShared != loc {
						t.Fatal("location permission mismatch")
					}
				}
			}
			if !found || seen[r.UserID] || !r.InApp || r.NotificationID <= 0 || r.PushStatus != "unavailable" {
				t.Fatal("unexpected safety recipient or provider state")
			}
			seen[r.UserID] = true
		}
	}
	readAlert := func(role string, id int64, location bool) {
		t.Helper()
		var result struct {
			ID, SenderID int64
			Coordinates  *locationPoint
		}
		data := request(role, "GET", alertPath(id), nil, 200)
		decode(data, &result)
		if result.ID != id || result.SenderID != owner.id || (result.Coordinates != nil) != location {
			t.Fatal("alert access/scope mismatch")
		}
		if location && (!result.Coordinates.valid() || *result.Coordinates.Latitude != *fixture.Points[0].Latitude || *result.Coordinates.Longitude != *fixture.Points[0].Longitude) {
			t.Fatal("alert coordinate mismatch")
		}
	}
	request("", "GET", "/api/users/trusted-contacts", nil, 401)
	invite("owner", true, true, 400)
	versions := map[string]int64{}
	for _, spec := range fixture.Contacts {
		c := invite(spec.Role, spec.RequestSafety, spec.RequestLocation, 201)
		if c.Version <= 0 || c.Status != "pending" || c.ReceiveSafety || c.ReceiveEmergencyLocation {
			t.Fatal("initial invitation granted permission")
		}
		versions[spec.Role] = c.Version
		contactEvents(spec.Role)
	}
	invite("blocked", true, true, 409)
	events(nil)
	request("pending-contact", "POST", path("owner", "/decline"), nil, 204)
	contactEvents("pending-contact")
	oldPending := versions["pending-contact"]
	c := invite("pending-contact", true, true, 201)
	contactEvents("pending-contact")
	versions["pending-contact"] = c.Version
	if c.Version == oldPending {
		t.Fatal("reinvitations reused version")
	}
	accept("pending-contact", oldPending, false, true, 409)
	accept("blocker", c.Version, true, true, 404)
	events(nil)
	for _, spec := range fixture.Contacts[:2] {
		accept(spec.Role, versions[spec.Role], spec.AcceptSafety, spec.AcceptLocation, 200)
		contactEvents(spec.Role)
	}
	accept("location-contact", versions["location-contact"], true, true, 200)
	events(nil)
	// Explicitly exercise both directions of blocking through actual routes.
	block := func(actor, target, method string) {
		t.Helper()
		request(actor, method, fmt.Sprintf("/api/users/%d/block", actors[target].id), nil, 200)
		recipients := []string{actor, target}
		w := map[string][]string{"privacy.updated": recipients}
		if method == "POST" {
			w["friend.updated"] = recipients
		}
		events(w)
	}
	block("owner", "blocked", "POST")
	block("blocker", "owner", "POST")
	invite("blocked", true, true, 403)
	invite("blocker", true, true, 403)
	events(nil)
	safe := post(0, 207)
	recipientSet(safe, map[string]bool{"location-contact": false, "safety-contact": false})
	events(map[string][]string{"feed.notification.updated": {"location-contact", "safety-contact"}})
	help := post(1, 207)
	recipientSet(help, map[string]bool{"location-contact": true, "safety-contact": false})
	events(map[string][]string{"feed.notification.updated": {"location-contact", "safety-contact"}})
	retry := post(1, 207)
	if retry.ID != help.ID || len(retry.Recipients) != len(help.Recipients) {
		t.Fatal("alert retry duplicated record")
	}
	for i, r := range retry.Recipients {
		if r.NotificationID != help.Recipients[i].NotificationID {
			t.Fatal("alert retry duplicated notification")
		}
	}
	events(nil)
	conflict := input(1)
	conflict.Kind = "safe"
	request("owner", "POST", alertsPath, conflict, 409)
	events(nil)
	readAlert("location-contact", help.ID, true)
	readAlert("safety-contact", help.ID, false)
	readAlert("location-contact", safe.ID, false)
	for _, role := range []string{"pending-contact", "blocked", "blocker"} {
		request(role, "GET", alertPath(help.ID), nil, 404)
	}
	start := func(roles ...string) trustedLocation {
		t.Helper()
		var v trustedLocation
		decode(request("owner", "POST", locationPath, fixture.Points[0], 201), &v)
		if !v.Active || v.Coordinates == nil || v.ExpiresAt == nil || v.UpdatedAt == nil || v.ExpiresAt.Sub(*v.UpdatedAt) != 2*time.Hour || len(v.RecipientIDs) != len(roles) {
			t.Fatal("invalid live location snapshot")
		}
		for i, role := range roles {
			if v.RecipientIDs[i] != actors[role].id {
				t.Fatal("wrong live location recipients")
			}
		}
		return v
	}
	readLocation := func(role string, point locationPoint) trustedLocation {
		t.Helper()
		var v trustedLocation
		decode(request(role, "GET", ownerLocation, nil, 200), &v)
		if !v.Active || v.OwnerID != owner.id || v.Coordinates == nil || !v.Coordinates.valid() || *v.Coordinates.Latitude != *point.Latitude || *v.Coordinates.Longitude != *point.Longitude || len(v.RecipientIDs) != 0 {
			t.Fatal("location recipient view mismatch")
		}
		return v
	}
	first := start("location-contact")
	request("owner", "POST", locationPath, fixture.Points[0], 409)
	readLocation("location-contact", fixture.Points[0])
	for _, role := range []string{"safety-contact", "pending-contact", "blocked", "blocker"} {
		request(role, "GET", ownerLocation, nil, 404)
	}
	request("owner-other-device", "PUT", locationPath, fixture.Points[1], 409)
	request("owner", "PUT", locationPath, fixture.Points[1], 429)
	exec("UPDATE trusted_live_locations SET updated_at=NOW()-INTERVAL '6 seconds' WHERE owner_id=$1", owner.id)
	request("owner", "PUT", locationPath, fixture.Points[1], 204)
	if v := readLocation("location-contact", fixture.Points[1]); !v.ExpiresAt.Equal(*first.ExpiresAt) {
		t.Fatal("update extended live location")
	}
	accept("pending-contact", versions["pending-contact"], false, true, 200)
	contactEvents("pending-contact")
	request("pending-contact", "GET", ownerLocation, nil, 404)
	request("pending-contact", "GET", alertPath(help.ID), nil, 404)
	// Fresh PostgreSQL and Redis clients with migration replay. Preserve exact
	// contact state, alert IDs, timestamps and location access/snapshot.
	contactSnapshot := request("owner", "GET", "/api/users/trusted-contacts", nil, 200)
	locationSnapshot := request("location-contact", "GET", ownerLocation, nil, 200)
	alertSnapshot := request("owner", "GET", alertPath(help.ID), nil, 200)
	fresh, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	db.Close()
	db = fresh
	sub.Close()
	rdb.Close()
	rdb = redis.NewClient(&redis.Options{Addr: addr})
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	// Lose just the fixture contact's positive cache to test the DB path.
	cacheKey := fmt.Sprintf("chatnet:auth:session:active:%d:%s", actors["location-contact"].id, actors["location-contact"].sid)
	if err := rdb.Del(ctx, cacheKey).Err(); err != nil {
		t.Fatal(err)
	}
	s = newServer()
	mux = s.routes()
	sub = rdb.Subscribe(ctx, channels...)
	defer sub.Close()
	for range channels {
		if _, err := sub.Receive(ctx); err != nil {
			t.Fatal(err)
		}
	}
	msgs = sub.Channel()
	for _, snap := range []struct {
		role, path string
		data       []byte
	}{{"owner", "/api/users/trusted-contacts", contactSnapshot}, {"location-contact", ownerLocation, locationSnapshot}, {"owner", alertPath(help.ID), alertSnapshot}} {
		if !bytes.Equal(request(snap.role, "GET", snap.path, nil, 200), snap.data) {
			t.Fatal("migration replay changed fixture state")
		}
	}
	// Changing requested consent ends old location and invalidates previous alert
	// grants, even after accepting the newer invitation.
	changed := invite("location-contact", true, false, 200)
	contactEvents("location-contact")
	if changed.Version == versions["location-contact"] || changed.Status != "pending" {
		t.Fatal("changed consent did not reset invitation")
	}
	request("location-contact", "GET", ownerLocation, nil, 404)
	request("location-contact", "GET", alertPath(help.ID), nil, 404)
	accept("location-contact", versions["location-contact"], true, false, 409)
	accept("location-contact", changed.Version, true, false, 200)
	contactEvents("location-contact")
	request("location-contact", "GET", alertPath(help.ID), nil, 404)
	retry = post(1, 207)
	if retry.ID != help.ID || len(retry.Recipients) != 2 || retry.Recipients[0].InApp || retry.Recipients[0].PushStatus != "revoked" || retry.Recipients[0].LocationShared || !retry.Recipients[1].InApp {
		t.Fatal("reconsent revived historical alert or changed original recipients")
	}
	events(nil)
	later := post(2, 207)
	recipientSet(later, map[string]bool{"location-contact": false, "safety-contact": false, "pending-contact": true})
	events(map[string][]string{"feed.notification.updated": {"location-contact", "safety-contact", "pending-contact"}})
	readAlert("pending-contact", later.ID, true)
	readAlert("location-contact", later.ID, false)
	start("pending-contact")
	request("owner", "DELETE", locationPath, nil, 204)
	request("pending-contact", "GET", ownerLocation, nil, 404)
	start("pending-contact")
	exec("UPDATE trusted_live_locations SET expires_at=NOW()-INTERVAL '1 second' WHERE owner_id=$1", owner.id)
	request("pending-contact", "GET", ownerLocation, nil, 404)
	if err := s.expireTrustedLocations(ctx); err != nil {
		t.Fatal(err)
	}
	var n int
	if err := db.QueryRow(ctx, "SELECT count(*) FROM trusted_live_locations WHERE owner_id=$1", owner.id).Scan(&n); err != nil || n != 0 {
		t.Fatal("expired live location retained")
	}
	start("pending-contact")
	block("pending-contact", "owner", "POST")
	request("pending-contact", "GET", ownerLocation, nil, 404)
	request("pending-contact", "GET", alertPath(later.ID), nil, 404)
	block("pending-contact", "owner", "DELETE")
	request("pending-contact", "GET", alertPath(later.ID), nil, 404)
	request("owner", "POST", locationPath, fixture.Points[0], 403)
	// With no location-authorized recipients, the server must discard the
	// submitted coordinates, while safety-only contacts still receive help.
	noLocation := post(3, 207)
	recipientSet(noLocation, map[string]bool{"location-contact": false, "safety-contact": false})
	events(map[string][]string{"feed.notification.updated": {"location-contact", "safety-contact"}})
	var lat, lon *float64
	if err := db.QueryRow(ctx, "SELECT latitude,longitude FROM safety_alerts WHERE id=$1", noLocation.ID).Scan(&lat, &lon); err != nil || lat != nil || lon != nil {
		t.Fatal("ungranted coordinates retained")
	}
	readAlert("safety-contact", noLocation.ID, false)
	// Re-granting requires a new consent version and explicit new start.
	// The block ended the friendship, so the pair must befriend again.
	low, high := orderedUserPair(owner.id, actors["pending-contact"].id)
	exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES($1,$2,$3,'accepted')", low, high, owner.id)
	freshInvite := invite("pending-contact", true, true, 201)
	contactEvents("pending-contact")
	accept("pending-contact", versions["pending-contact"], false, true, 409)
	accept("pending-contact", freshInvite.Version, false, true, 200)
	contactEvents("pending-contact")
	request("pending-contact", "GET", alertPath(later.ID), nil, 404)
	start("pending-contact")
	exec("DELETE FROM auth_sessions WHERE user_id=$1 AND session_id=$2", owner.id, owner.sid)
	if err := authx.InvalidateSessions(ctx, rdb, owner.id, owner.sid); err != nil {
		t.Fatal(err)
	}
	request("owner", "GET", locationPath, nil, 401)
	if ttl, err := rdb.TTL(ctx, fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", owner.id, owner.sid)).Result(); err != nil || ttl < 24*time.Hour || ttl > 25*time.Hour {
		t.Fatal("owner revocation marker must outlive access token", err)
	}
	request("pending-contact", "GET", ownerLocation, nil, 404)
	var stopped trustedLocation
	decode(request("owner-other-device", "GET", locationPath, nil, 200), &stopped)
	if stopped.Active || stopped.Coordinates != nil || len(stopped.RecipientIDs) != 0 {
		t.Fatal("other device retained revoked location")
	}
	if err := db.QueryRow(ctx, "SELECT count(*) FROM trusted_live_locations WHERE owner_id=$1", owner.id).Scan(&n); err != nil || n != 0 {
		t.Fatal("session revocation retained live location")
	}
	var alerts, recipients int
	if err := db.QueryRow(ctx, "SELECT count(*) FROM safety_alerts WHERE sender_id=$1", owner.id).Scan(&alerts); err != nil {
		t.Fatal(err)
	}
	if err := db.QueryRow(ctx, "SELECT count(*) FROM safety_alert_recipients r JOIN safety_alerts a ON a.id=r.alert_id WHERE a.sender_id=$1", owner.id).Scan(&recipients); err != nil {
		t.Fatal(err)
	}
	if alerts != 4 || recipients != 9 {
		t.Fatalf("durable safety counts %d/%d want 4/9", alerts, recipients)
	}
	t.Logf("standard safety: %d HTTP checks, %d Redis recipient observations, 6 actors, %d alerts, %d durable notifications", checks, observations, alerts, recipients)
}
