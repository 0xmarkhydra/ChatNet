package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/mediax"
	"context"
	"encoding/json"
	"fmt"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"strings"
	"testing"
	"time"
)

func TestTravelStageVersioningIntegration(t *testing.T) {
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
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	const secret = "stage-version-fixture"
	var ids [3]int64
	var names, tokens [3]string
	var sessionKeys []string
	var rateStart int64
	rateKeys := func(start, end int64) []string {
		var keys []string
		for bucket := start; bucket <= end; bucket++ {
			for _, uid := range ids {
				for _, scope := range []string{"travel-offline", "travel-stage-editor", "travel-stage-write", "travel-stages"} {
					keys = append(keys, fmt.Sprintf("chatnet:rate:feed:%s:%d:%d", scope, bucket, uid))
				}
			}
		}
		return keys
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		keys := sessionKeys
		if rateStart != 0 {
			keys = append(keys, rateKeys(rateStart, time.Now().Unix()/60)...)
		}
		if len(keys) == 0 {
			return
		}
		if e := rdb.Del(cleanup, keys...).Err(); e != nil {
			t.Error(e)
			return
		}
		if n, e := rdb.Exists(cleanup, keys...).Result(); e != nil || n != 0 {
			t.Error("stage version fixture keys remain", e)
		}
	}()
	for i := range ids {
		names[i] = fmt.Sprintf("stage_version_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		keys := []string{
			fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[i], sid),
			fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[i], sid),
		}
		if n, e := rdb.Exists(ctx, keys...).Result(); e != nil || n != 0 {
			t.Fatal("stage version fixture session keys occupied", e)
		}
		sessionKeys = append(sessionKeys, keys...)
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", names[i]+"-fixture", ids[i], sid)
		tokens[i], err = authx.Sign(secret, ids[i], names[i], names[i], sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	bucket := time.Now().Unix() / 60
	if n, e := rdb.Exists(ctx, rateKeys(bucket, bucket)...).Result(); e != nil || n != 0 {
		t.Fatal("stage version fixture rate keys occupied", e)
	}
	rateStart = bucket
	trip := uuid.NewString()
	exec("INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2::uuid,'stage fixture','fixture','2026-12-24','2026-12-27')", ids[0], trip)
	defer db.Exec(context.Background(), "DELETE FROM travel_trips WHERE user_id=$1 AND id=$2::uuid", ids[0], trip)
	exec("INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) VALUES($1,$2::uuid,$3,TRUE),($1,$2::uuid,$4,FALSE)", ids[0], trip, ids[1], ids[2])
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.mountTravelPassport(mux)
	req := func(actor int, method, path, body string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	call := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		w := req(actor, method, path, body)
		if w.Code != status {
			t.Fatalf("%s %s actor %d: %d want %d: %s", method, path, actor, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	owner := "/api/feed/travel/me/trips/" + trip
	shared := "/api/feed/travel/shared/" + names[0] + "/" + trip + "/stages"
	own := owner + "/stages"
	grant := owner + "/members/" + names[1] + "/editor"
	item := uuid.NewString()
	legacy := `{"day":"2026-12-24","note":"original"}`
	call(0, "PUT", own+"/"+item, legacy, 204)
	call(0, "PUT", own+"/"+item, legacy, 204)
	list := func(actor int, path string) []travelStage {
		t.Helper()
		var v struct {
			Stages []travelStage `json:"stages"`
		}
		if e := json.Unmarshal(call(actor, "GET", path, "", 200), &v); e != nil {
			t.Fatal(e)
		}
		return v.Stages
	}
	if v := list(0, own); len(v) != 1 || v[0].Version != 1 {
		t.Fatal("legacy replay changed version", v)
	}
	edit := func(note string, v int64) string {
		return fmt.Sprintf(`{"day":"2026-12-24","note":%q,"version":%d}`, note, v)
	}
	call(1, "PUT", shared+"/"+item, edit("denied", 1), 403)
	call(2, "GET", "/api/feed/travel/shared/"+names[0]+"/"+trip+"/stages", "", 404)
	call(0, "PUT", grant, `{"canEdit":true}`, 200)
	if v := list(1, shared); len(v) != 1 || v[0].Version != 1 {
		t.Fatal("shared stage missing")
	}
	sub := rdb.Subscribe(ctx, authx.UserChannel(ids[1]))
	defer sub.Close()
	if _, err = sub.Receive(ctx); err != nil {
		t.Fatal(err)
	}
	events := sub.Channel()
	type result struct {
		who int
		w   *httptest.ResponseRecorder
	}
	race := func(method0, path0, body0, method1, path1, body1 string) (result, result) {
		t.Helper()
		ready := make(chan struct{})
		out := make(chan result, 2)
		go func() { <-ready; out <- result{0, req(0, method0, path0, body0)} }()
		go func() { <-ready; out <- result{1, req(1, method1, path1, body1)} }()
		close(ready)
		a, b := <-out, <-out
		if a.w.Code == 409 {
			a, b = b, a
		}
		if a.w.Code != 204 || b.w.Code != 409 {
			t.Fatalf("race %d %d %s %s", a.w.Code, b.w.Code, a.w.Body.String(), b.w.Body.String())
		}
		return a, b
	}
	latest := func(raw []byte) travelStage {
		t.Helper()
		var v struct {
			Latest travelStage `json:"latest"`
		}
		if e := json.Unmarshal(raw, &v); e != nil {
			t.Fatal(e)
		}
		if v.Latest.UpdatedAt == nil || v.Latest.UpdatedBy == nil {
			t.Fatal("missing editor/time")
		}
		return v.Latest
	}
	winner, loser := race("PUT", own+"/"+item, edit("owner wins", 1), "PUT", shared+"/"+item, edit("editor wins", 1))
	v := latest(loser.w.Body.Bytes())
	if v.Version != 2 || *v.UpdatedBy != ids[winner.who] || v.Note == "" {
		t.Fatalf("wrong conflict %+v", v)
	}
	select {
	case m := <-events:
		if !strings.Contains(m.Payload, "travel.updated") {
			t.Fatal("missing stage invalidation")
		}
	case <-time.After(2 * time.Second):
		t.Fatal("missing stage update")
	}
	call(0, "DELETE", own+"/"+item, "", 409)
	winner, loser = race("PUT", own+"/"+item, edit("new owner edit", 2), "DELETE", shared+"/"+item+"?version=2", "")
	v = latest(loser.w.Body.Bytes())
	if v.Version != 3 || *v.UpdatedBy != ids[winner.who] {
		t.Fatal("wrong delete/edit conflict")
	}
	if !v.Deleted {
		call(0, "DELETE", own+"/"+item+"?version=3", "", 204)
	}
	v = latest(call(0, "PUT", own+"/"+item, edit("stale", 2), 409))
	if !v.Deleted || v.Note != "" {
		t.Fatal("deleted stage resurrected or data leaked")
	}
	a, b := uuid.NewString(), uuid.NewString()
	call(0, "PUT", own+"/"+a, legacy, 204)
	call(0, "PUT", own+"/"+b, legacy, 204)
	order := fmt.Sprintf(`{"items":[{"id":%q,"version":1,"position":2},{"id":%q,"version":1,"position":1}]}`, a, b)
	call(1, "PUT", shared+"/order", order, 204)
	call(1, "PUT", shared+"/order", order, 409)
	if v := list(0, own); len(v) != 2 || v[0].ID != b || v[1].ID != a || v[0].Version != 2 || v[1].Version != 2 {
		t.Fatalf("wrong order %+v", v)
	}
	c := uuid.NewString()
	call(0, "PUT", own+"/"+c, legacy, 204)
	call(0, "DELETE", own+"/"+c, "", 204)
	if !latest(call(0, "PUT", own+"/"+c, legacy, 409)).Deleted {
		t.Fatal("legacy retry resurrected stage")
	}
	call(0, "PUT", grant, `{"canEdit":false}`, 200)
	call(1, "PUT", shared+"/"+a, edit("denied", 2), 403)

	for _, old := range list(0, own) {
		if old.StartsAt != nil || old.Name != nil || old.Done == nil || *old.Done {
			t.Fatal("legacy stage defaults", old)
		}
	}
	stage := uuid.NewString()
	call(0, "PUT", own+"/"+stage, `{"day":"2026-12-24","name":"Station","startsAt":"7:45","done":true}`, 400)
	call(0, "PUT", own+"/"+stage, `{"day":"2026-12-24","name":"Station","startsAt":"24:00","done":true}`, 400)
	call(0, "PUT", own+"/"+stage, `{"day":"2026-12-24","name":"Station","startsAt":"07:45","done":true}`, 204)
	getStage := func(actor int, path, id string) travelStage {
		t.Helper()
		for _, x := range list(actor, path) {
			if x.ID == id {
				return x
			}
		}
		t.Fatal("stage missing", id)
		return travelStage{}
	}
	checkFields := func(v travelStage, wantVersion int64) {
		t.Helper()
		if v.Version != wantVersion || v.StartsAt == nil || *v.StartsAt != "07:45" || v.Name == nil || *v.Name != "Station" || v.Done == nil || !*v.Done {
			t.Fatal("metadata not preserved", v)
		}
	}
	checkFields(getStage(0, own, stage), 1)
	// Legacy editor knows version/day/note but none of the new fields.
	call(0, "PUT", own+"/"+stage, edit("legacy edit", 1), 204)
	checkFields(getStage(0, own, stage), 2)
	call(1, "PUT", shared+"/"+stage, `{"day":"2026-12-24","note":"denied","version":2,"done":false}`, 403)
	call(0, "PUT", grant, `{"canEdit":true}`, 200)
	_, lost := race("PUT", own+"/"+stage, edit("owner edit", 2), "PUT", shared+"/"+stage, edit("member edit", 2))
	checkFields(latest(lost.w.Body.Bytes()), 3)
	var pkg travelOfflinePackage
	if e := json.Unmarshal(call(0, "GET", owner+"/offline-package", "", 200), &pkg); e != nil {
		t.Fatal(e)
	}
	found := false
	for _, x := range pkg.Stages {
		if x.ID == stage {
			checkFields(x, 3)
			found = true
		}
	}
	if !found {
		t.Fatal("metadata missing from offline package")
	}
	early, late := uuid.NewString(), uuid.NewString()
	call(0, "PUT", own+"/"+early, `{"day":"2026-12-24","name":"Early","startsAt":"06:45","position":0}`, 204)
	call(0, "PUT", own+"/"+late, `{"day":"2026-12-25","name":"Tomorrow","startsAt":"01:00","position":0}`, 204)
	vlist := list(0, own)
	if len(vlist) != 5 || vlist[0].ID != early || vlist[1].ID != stage || vlist[4].ID != late {
		t.Fatal("order day/position/time", vlist)
	}
	call(1, "PUT", shared+"/"+stage, `{"day":"2026-12-24","note":"clear","version":3,"startsAt":null,"name":null,"done":false}`, 204)
	cleared := getStage(0, own, stage)
	if cleared.StartsAt != nil || cleared.Name != nil || cleared.Done == nil || *cleared.Done {
		t.Fatal("explicit clear", cleared)
	}
	t.Run("stage photos survive shared edits and offline sync", func(t *testing.T) {
		configureAlbumTestStore(t, s)
		photoStage := uuid.NewString()
		photos := make([]mediax.AttachmentInput, 4)
		for i := range photos {
			name := fmt.Sprintf("photo-%d.jpg", i)
			photos[i] = mediax.AttachmentInput{StorageRef: fmt.Sprintf("s3://album/chatnet/feed/%d/%s", ids[0], name), Name: name, SizeBytes: 123, ContentType: "image/jpeg", Kind: "image"}
		}
		body, e := json.Marshal(map[string]any{"day": "2026-12-25", "note": "Scenery", "photos": photos})
		if e != nil {
			t.Fatal(e)
		}
		call(0, "PUT", own+"/"+photoStage, string(body), 204)
		call(0, "PUT", own+"/"+photoStage, string(body), 204)
		checkPhotos := func(v travelStage, version int64, signed bool) {
			t.Helper()
			if v.Version != version || len(v.Photos) != len(photos) {
				t.Fatalf("photo stage version/count: %d/%d", v.Version, len(v.Photos))
			}
			for i, a := range v.Photos {
				want := photos[i]
				if a.StorageRef != want.StorageRef || a.Name != want.Name || a.SizeBytes != want.SizeBytes || a.Kind != want.Kind || a.ContentType != want.ContentType {
					t.Fatalf("photo %d metadata or order changed", i)
				}
				if signed {
					u, err := url.Parse(a.URL)
					if err != nil || u.Path != "/album/"+strings.TrimPrefix(want.StorageRef, "s3://album/") || u.Query().Get("X-Amz-Signature") == "" {
						t.Fatalf("photo %d missing correct temporary URL", i)
					}
				} else if a.URL != "" {
					t.Fatalf("photo %d persisted a temporary URL", i)
				}
			}
		}
		checkPhotos(getStage(0, own, photoStage), 1, true)
		checkPhotos(getStage(1, shared, photoStage), 1, true)
		call(1, "PUT", shared+"/"+photoStage, `{"day":"2026-12-25","note":"Scenery revisited","version":1}`, 204)
		checkPhotos(getStage(0, own, photoStage), 2, true)
		checkPhotos(getStage(1, shared, photoStage), 2, true)
		var persisted travelStage
		if err := db.QueryRow(ctx, "SELECT photos, version FROM travel_trip_stages WHERE user_id=$1 AND trip_id=$2::uuid AND id=$3::uuid", ids[0], trip, photoStage).Scan(&persisted.Photos, &persisted.Version); err != nil {
			t.Fatal(err)
		}
		checkPhotos(persisted, 2, false)
		var offline travelOfflinePackage
		if err := json.Unmarshal(call(0, "GET", owner+"/offline-package", "", 200), &offline); err != nil {
			t.Fatal(err)
		}
		found := false
		for _, v := range offline.Stages {
			if v.ID == photoStage {
				checkPhotos(v, 2, false)
				found = true
			}
		}
		if !found {
			t.Fatal("photo stage missing offline")
		}
		files := map[string]offlineFile{}
		for _, f := range offline.Files {
			if f.Resource == "stage" && f.ResourceID == photoStage {
				if _, dup := files[f.Name]; dup {
					t.Fatal("duplicate offline photo manifest entry")
				}
				files[f.Name] = f
			}
		}
		if len(files) != len(photos) {
			t.Fatal("offline photo manifest count")
		}
		for _, a := range photos {
			f := files[a.Name]
			if f.ContentType != a.ContentType || f.SizeBytes != a.SizeBytes || f.MetadataURL != own {
				t.Fatal("offline photo manifest mismatch")
			}
		}
		// Reorder the same four photos, then remove one. A metadata-only
		// gallery edit must preserve the remaining media and synchronize the
		// offline manifest with the exact stage version.
		photos = []mediax.AttachmentInput{photos[3], photos[1], photos[0], photos[2]}
		photoBody := func(version int64, items []mediax.AttachmentInput) string {
			t.Helper()
			b, err := json.Marshal(map[string]any{"day": "2026-12-25", "note": "Scenery revisited", "version": version, "photos": items})
			if err != nil {
				t.Fatal(err)
			}
			return string(b)
		}
		call(0, "PUT", own+"/"+photoStage, photoBody(2, photos), 204)
		checkPhotos(getStage(0, own, photoStage), 3, true)
		checkPhotos(getStage(1, shared, photoStage), 3, true)
		call(0, "PUT", own+"/"+photoStage, photoBody(0, photos), 204)
		checkPhotos(getStage(0, own, photoStage), 3, true)
		tooMany := append(append([]mediax.AttachmentInput(nil), photos...), photos[0])
		call(0, "PUT", own+"/"+photoStage, photoBody(3, tooMany), 400)
		checkPhotos(getStage(1, shared, photoStage), 3, true)
		removed := photos[1].Name
		photos = []mediax.AttachmentInput{photos[0], photos[2], photos[3]}
		call(0, "PUT", own+"/"+photoStage, photoBody(3, photos), 204)
		checkPhotos(getStage(0, own, photoStage), 4, true)
		checkPhotos(getStage(1, shared, photoStage), 4, true)
		if err := db.QueryRow(ctx, "SELECT photos, version FROM travel_trip_stages WHERE user_id=$1 AND trip_id=$2::uuid AND id=$3::uuid", ids[0], trip, photoStage).Scan(&persisted.Photos, &persisted.Version); err != nil {
			t.Fatal(err)
		}
		checkPhotos(persisted, 4, false)
		offline = travelOfflinePackage{}
		if err := json.Unmarshal(call(0, "GET", owner+"/offline-package", "", 200), &offline); err != nil {
			t.Fatal(err)
		}
		found = false
		for _, v := range offline.Stages {
			if v.ID == photoStage {
				checkPhotos(v, 4, false)
				found = true
			}
		}
		if !found {
			t.Fatal("edited stage missing offline")
		}
		files = map[string]offlineFile{}
		for _, f := range offline.Files {
			if f.Resource == "stage" && f.ResourceID == photoStage {
				if _, dup := files[f.Name]; dup || f.Name == removed {
					t.Fatal("duplicate or removed photo retained in offline manifest")
				}
				files[f.Name] = f
			}
		}
		if len(files) != len(photos) {
			t.Fatal("edited offline manifest count")
		}
		for _, a := range photos {
			f := files[a.Name]
			if f.ContentType != a.ContentType || f.SizeBytes != a.SizeBytes || f.MetadataURL != own {
				t.Fatal("edited offline manifest metadata mismatch")
			}
		}
	})
}

func TestTravelStageMetadataBoundaries(t *testing.T) {
	oldTime, oldName := "11:20", "Old station"
	longName := strings.Repeat("旅", 160)
	for _, tc := range []struct {
		name, body string
		wantOK     bool
		wantTime   *string
		wantName   *string
	}{
		{"omitted preserves existing", `{}`, true, &oldTime, &oldName},
		{"clear time only", `{"startsAt":null}`, true, nil, &oldName},
		{"clear name only", `{"name":null}`, true, &oldTime, nil},
		{"blank name clears", `{"name":"  "}`, true, &oldTime, nil},
		{"trim name", `{"name":"  Nhà ga  "}`, true, &oldTime, new("Nhà ga")},
		{"earliest time", `{"startsAt":"00:00"}`, true, new("00:00"), &oldName},
		{"latest time", `{"startsAt":"23:59"}`, true, new("23:59"), &oldName},
		{"exact unicode name limit", fmt.Sprintf(`{"name":%q}`, longName), true, &oldTime, &longName},
		{"above unicode name limit", fmt.Sprintf(`{"name":%q}`, longName+"旅"), false, nil, nil},
		{"invalid hour", `{"startsAt":"24:00"}`, false, nil, nil},
		{"invalid minute", `{"startsAt":"08:60"}`, false, nil, nil},
		{"missing leading zero", `{"startsAt":"8:05"}`, false, nil, nil},
		{"seconds not accepted", `{"startsAt":"08:05:00"}`, false, nil, nil},
		{"numeric time", `{"startsAt":805}`, false, nil, nil},
		{"numeric name", `{"name":123}`, false, nil, nil},
	} {
		t.Run(tc.name, func(t *testing.T) {
			var in travelStageInput
			if err := json.Unmarshal([]byte(tc.body), &in); err != nil {
				t.Fatal(err)
			}
			stage := travelStage{StartsAt: &oldTime, Name: &oldName}
			if got := in.metadata(&stage); got != tc.wantOK {
				t.Fatalf("valid=%v want %v", got, tc.wantOK)
			}
			if !tc.wantOK {
				return
			}
			equal := func(a, b *string) bool {
				return a == nil && b == nil || a != nil && b != nil && *a == *b
			}
			if !equal(stage.StartsAt, tc.wantTime) || !equal(stage.Name, tc.wantName) {
				t.Fatalf("metadata mismatch: %+v", stage)
			}
		})
	}
}
