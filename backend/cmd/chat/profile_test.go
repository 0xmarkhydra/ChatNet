package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"image"
	"image/color"
	"image/png"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	profiledomain "chatnet/cmd/chat/internal/profile"
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/objectstore"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestNormalizeProfileUsername(t *testing.T) {
	username, err := profiledomain.NormalizeUsername(" Mong.LV-36 ")
	if err != nil {
		t.Fatalf("valid username rejected: %v", err)
	}
	if username != "mong.lv-36" {
		t.Fatalf("unexpected normalized username: %q", username)
	}

	for _, value := range []string{"mo", "-mong", "mong_", "mông", "mong lv"} {
		if _, err := profiledomain.NormalizeUsername(value); err == nil {
			t.Fatalf("invalid username accepted: %q", value)
		}
	}
}

func TestNormalizeProfileDisplayName(t *testing.T) {
	displayName, err := profiledomain.NormalizeDisplayName("  Lê Văn Mong  ")
	if err != nil {
		t.Fatalf("valid display name rejected: %v", err)
	}
	if displayName != "Lê Văn Mong" {
		t.Fatalf("unexpected display name: %q", displayName)
	}

	for _, value := range []string{"", "   ", "Mong\nAdmin"} {
		if _, err := profiledomain.NormalizeDisplayName(value); err == nil {
			t.Fatalf("invalid display name accepted: %q", value)
		}
	}
}

func TestProfileUpdateCommitRecoveryIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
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
	const secret = "profile-update-recovery-fixture"
	var ids [2]int64
	var names [2]string
	var tokens, sessions [3]string
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, sql, args...); e != nil {
			t.Fatal(e)
		}
	}
	session := func(actor int, id int64, name string) {
		t.Helper()
		sid := uuid.NewString()
		sessions[actor] = sid
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", sid+"-fixture", id, sid)
		token, e := authx.Sign(secret, id, name, "Profile Fixture", sid)
		if e != nil {
			t.Fatal(e)
		}
		tokens[actor] = token
	}
	for i := range ids {
		names[i] = fmt.Sprintf("profile_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name,bio,city,workplace,school) VALUES($1,$2,'!','Profile Fixture','old bio','old city','old work','old school') RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		session(i, ids[i], names[i])
		if i == 0 {
			session(2, ids[i], names[i])
		}
	}
	s := &server{db: db, jwtSecret: secret}
	mux := http.NewServeMux()
	for pattern, h := range map[string]http.HandlerFunc{"GET /api/profile": s.getProfile, "PUT /api/profile": s.updateProfile, "GET /api/users/{username}/profile": s.getUserProfile} {
		mux.Handle(pattern, authx.SessionMiddleware(secret, db, h))
	}
	req := func(actor int, method, path, body string, want int) string {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		if actor >= 0 {
			r.Header.Set("Authorization", "Bearer "+tokens[actor])
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("%s %s actor %d: status %d want %d", method, path, actor, w.Code, want)
		}
		if actor >= 0 && w.Header().Get("Cache-Control") != "no-store" {
			t.Fatal("profile response cacheable")
		}
		return w.Body.String()
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if e := db.QueryRow(ctx, `SELECT jsonb_build_object(
  'users',(SELECT COALESCE(jsonb_agg(to_jsonb(u) ORDER BY id),'[]') FROM users u WHERE id=ANY($1)),
  'sessions',(SELECT COALESCE(jsonb_agg(to_jsonb(s) ORDER BY session_id),'[]') FROM auth_sessions s WHERE user_id=ANY($1)))::text`, ids[:]).Scan(&state); e != nil {
			t.Fatal(e)
		}
		return state
	}
	path := func(name string) string { return "/api/users/" + name + "/profile" }
	views := func(name string) [5]string {
		t.Helper()
		return [5]string{req(0, "GET", "/api/profile", "", 200), req(2, "GET", "/api/profile", "", 200), req(1, "GET", "/api/profile", "", 200), req(1, "GET", path(name), "", 200), req(0, "GET", path(names[1]), "", 200)}
	}
	update := func(actor int, body string) profileState {
		t.Helper()
		var result profileUpdateResponse
		if e := json.Unmarshal([]byte(req(actor, "PUT", "/api/profile", body, 200)), &result); e != nil {
			t.Fatal(e)
		}
		claims, e := authx.Parse(secret, result.Token)
		if e != nil || claims.UserID != ids[0] || claims.SessionID != sessions[actor] || claims.Username != result.Username || claims.DisplayName != result.DisplayName {
			t.Fatal("refreshed token identity/session mismatch", e)
		}
		tokens[actor] = result.Token
		return result.profileState
	}
	fault := func(actor int, body, name string) {
		t.Helper()
		before, prior := snapshot(), views(name)
		ident := fmt.Sprintf("profile_update_commit_%d", ids[0])
		exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture profile commit failure'; END $$")
		defer exec("DROP FUNCTION " + ident + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER UPDATE ON users DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.id=%d) EXECUTE FUNCTION %s()", ident, ids[0], ident))
		defer exec("DROP TRIGGER " + ident + " ON users")
		response := req(actor, "PUT", "/api/profile", body, 500)
		if strings.Contains(response, `"token"`) || snapshot() != before || views(name) != prior {
			t.Fatal("failed profile write exposed token or changed durable state/device views")
		}
	}
	req(-1, "GET", "/api/profile", "", 401)
	renamed := fmt.Sprintf("updated_%d", ids[0])
	modern := fmt.Sprintf(`{"username":%q,"displayName":" Đà Nẵng 旅 ","bio":"Hành trình 🌏","city":"Huế","workplace":"Travel","school":"Trường"}`, strings.ToUpper(renamed))
	fault(0, modern, names[0])
	req(1, "GET", path(renamed), "", 404)
	first := update(2, modern)
	if first.Username != renamed || first.DisplayName != "Đà Nẵng 旅" || first.Bio != "Hành trình 🌏" || first.City != "Huế" || first.Workplace != "Travel" || first.School != "Trường" {
		t.Fatal("profile retry lost fields")
	}
	req(1, "GET", path(names[0]), "", 404)
	current := views(renamed)
	if current[0] != current[1] {
		t.Fatal("existing session did not see profile rename")
	}
	legacy := fmt.Sprintf(`{"username":%q,"displayName":"Legacy update","city":""}`, renamed)
	fault(2, legacy, renamed)
	second := update(0, legacy)
	if second.DisplayName != "Legacy update" || second.City != "" || second.Bio != first.Bio || second.Workplace != first.Workplace || second.School != first.School {
		t.Fatal("legacy update lost omitted fields")
	}
	final := views(renamed)
	if final[0] != final[1] || final[2] != current[2] || final[4] != current[4] {
		t.Fatal("cross-session or peer isolation failed")
	}
	before := snapshot()
	req(2, "PUT", "/api/profile", fmt.Sprintf(`{"username":%q,"displayName":"duplicate"}`, names[1]), 409)
	req(2, "PUT", "/api/profile", fmt.Sprintf(`{"username":%q,"displayName":"invalid","bio":%q}`, renamed, strings.Repeat("界", 161)), 400)
	if snapshot() != before || views(renamed) != final {
		t.Fatal("invalid or duplicate profile write mutated state")
	}
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	if snapshot() != before || views(renamed) != final {
		t.Fatal("migration replay changed profile or session data")
	}
	// All profile text limits must be measured in runes, not UTF-8 bytes.
	maxFields := map[string]string{
		"username":    renamed,
		"displayName": strings.Repeat("旅", 100),
		"bio":         strings.Repeat("🌿", 160),
		"city":        strings.Repeat("界", 100),
		"workplace":   strings.Repeat("ế", 160),
		"school":      strings.Repeat("학", 160),
	}
	jsonBody := func(fields map[string]string) string {
		t.Helper()
		b, e := json.Marshal(fields)
		if e != nil {
			t.Fatal(e)
		}
		return string(b)
	}
	exactFields := func(p profileState, want map[string]string) {
		t.Helper()
		if p.Username != want["username"] || p.DisplayName != want["displayName"] || p.Bio != want["bio"] || p.City != want["city"] || p.Workplace != want["workplace"] || p.School != want["school"] {
			t.Fatal("profile boundary values changed")
		}
	}
	checkFields := func(want map[string]string) {
		t.Helper()
		for _, raw := range []string{req(0, "GET", "/api/profile", "", 200), req(2, "GET", "/api/profile", "", 200), req(1, "GET", path(renamed), "", 200)} {
			var p profileState
			if e := json.Unmarshal([]byte(raw), &p); e != nil {
				t.Fatal(e)
			}
			exactFields(p, want)
		}
	}
	trimmed := map[string]string{}
	for k, v := range maxFields {
		trimmed[k] = "　" + v + " "
	}
	exactFields(update(2, jsonBody(trimmed)), maxFields)
	checkFields(maxFields)
	maxSnapshot, maxViews := snapshot(), views(renamed)
	for _, field := range []string{"displayName", "bio", "city", "workplace", "school"} {
		bad := map[string]string{}
		for k, v := range maxFields {
			bad[k] = v
		}
		bad[field] += "界"
		req(0, "PUT", "/api/profile", jsonBody(bad), 400)
		if snapshot() != maxSnapshot || views(renamed) != maxViews {
			t.Fatalf("over-limit %s changed profile", field)
		}
	}
	// A legacy client may omit the other fields while explicitly clearing one.
	maxFields["bio"] = ""
	exactFields(update(0, jsonBody(map[string]string{"username": renamed, "displayName": maxFields["displayName"], "bio": ""})), maxFields)
	checkFields(maxFields)
	restored := map[string]string{"username": renamed, "displayName": second.DisplayName, "bio": second.Bio, "city": second.City, "workplace": second.Workplace, "school": second.School}
	exactFields(update(2, jsonBody(restored)), restored)
	checkFields(restored)
	// Real PNG bytes in a local S3-compatible fixture; no provider outside this test.
	objects := map[string][]byte{}
	objectPath := func(owner int64, file string) string {
		return fmt.Sprintf("/fixture/chatnet/profile/%d/%s", owner, file)
	}
	storageRef := func(owner int64, file string) string {
		return fmt.Sprintf("s3://fixture/chatnet/profile/%d/%s", owner, file)
	}
	for i, file := range []string{"avatar-old.png", "avatar-new.png", "cover.png", "peer.png"} {
		owner := ids[0]
		if file == "peer.png" {
			owner = ids[1]
		}
		img := image.NewRGBA(image.Rect(0, 0, 2, 2))
		img.Set(0, 0, color.RGBA{R: uint8(i + 1), G: 42, A: 255})
		var out bytes.Buffer
		if e := png.Encode(&out, img); e != nil {
			t.Fatal(e)
		}
		objects[objectPath(owner, file)] = out.Bytes()
	}
	var heads, deletes atomic.Int64
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		data, ok := objects[r.URL.Path]
		if !ok {
			w.WriteHeader(404)
			return
		}
		if r.Method == http.MethodDelete {
			deletes.Add(1)
			w.WriteHeader(204)
			return
		}
		if r.Method != http.MethodHead && r.Method != http.MethodGet {
			t.Error("unexpected fixture storage request")
			w.WriteHeader(405)
			return
		}
		w.Header().Set("Content-Type", "image/png")
		w.Header().Set("Content-Length", fmt.Sprint(len(data)))
		if r.Method == http.MethodHead {
			heads.Add(1)
			w.WriteHeader(200)
			return
		}
		_, _ = w.Write(data)
	}))
	defer provider.Close()
	for k, v := range map[string]string{"S3_ENDPOINT": provider.URL, "S3_BUCKET": "fixture", "S3_REGION": "us-east-1", "S3_ACCESS_KEY_ID": "fixture", "S3_SECRET_ACCESS_KEY": "fixture", "S3_FORCE_PATH_STYLE": "true"} {
		t.Setenv(k, v)
	}
	s.storage = objectstore.NewFromEnv()
	mux.Handle("PUT /api/profile/media", authx.SessionMiddleware(secret, db, http.HandlerFunc(s.updateProfileMedia)))
	mux.HandleFunc("GET /api/users/{username}/avatar", func(w http.ResponseWriter, r *http.Request) { s.profileAsset(w, r, "avatar") })
	mux.HandleFunc("GET /api/users/{username}/cover", func(w http.ResponseWriter, r *http.Request) { s.profileAsset(w, r, "cover") })
	mediaBody := func(kind string, owner int64, file string) string {
		if file == "" {
			return fmt.Sprintf(`{"kind":%q,"attachment":null}`, kind)
		}
		return fmt.Sprintf(`{"kind":%q,"attachment":{"storageRef":%q,"name":%q,"sizeBytes":%d,"contentType":"image/png","kind":"image"}}`, kind, storageRef(owner, file), file, len(objects[objectPath(owner, file)]))
	}
	asset := func(name, kind string, owner int64, file string) {
		t.Helper()
		r := httptest.NewRequest("GET", "/api/users/"+name+"/"+kind, nil).WithContext(ctx)
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if file == "" {
			if w.Code != 404 {
				t.Fatal("removed asset still visible", w.Code)
			}
			return
		}
		if w.Code != 307 || w.Header().Get("Cache-Control") != "no-store" {
			t.Fatal("fixture asset redirect failed", w.Code)
		}
		u, e := url.Parse(w.Header().Get("Location"))
		if e != nil {
			t.Fatal(e)
		}
		local, e := url.Parse(provider.URL)
		if e != nil || u.Host != local.Host || u.Scheme != local.Scheme || u.Path != objectPath(owner, file) {
			t.Fatal("asset redirect not exact local fixture object")
		}
		response, e := provider.Client().Get(u.String())
		if e != nil {
			t.Fatal(e)
		}
		defer response.Body.Close()
		data, e := io.ReadAll(io.LimitReader(response.Body, 1024))
		if e != nil || response.StatusCode != 200 || !bytes.Equal(data, objects[objectPath(owner, file)]) {
			t.Fatal("asset bytes changed", response.StatusCode, e)
		}
	}
	// Set initially known media via actual API on both owner and peer.
	req(0, "PUT", "/api/profile/media", mediaBody("avatar", ids[0], "avatar-old.png"), 200)
	req(0, "PUT", "/api/profile/media", mediaBody("cover", ids[0], "cover.png"), 200)
	req(1, "PUT", "/api/profile/media", mediaBody("avatar", ids[1], "peer.png"), 200)
	asset(renamed, "avatar", ids[0], "avatar-old.png")
	asset(renamed, "cover", ids[0], "cover.png")
	asset(names[1], "avatar", ids[1], "peer.png")
	mediaFault := func(actor int, body, oldAvatar, oldCover string) {
		t.Helper()
		before, prior := snapshot(), views(renamed)
		ident := fmt.Sprintf("profile_media_commit_%d", ids[0])
		exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture media commit failure'; END $$")
		defer exec("DROP FUNCTION " + ident + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER UPDATE ON users DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.id=%d) EXECUTE FUNCTION %s()", ident, ids[0], ident))
		defer exec("DROP TRIGGER " + ident + " ON users")
		req(actor, "PUT", "/api/profile/media", body, 500)
		if snapshot() != before || views(renamed) != prior || deletes.Load() != 0 {
			t.Fatal("failed media update changed profile or deleted object")
		}
		asset(renamed, "avatar", ids[0], oldAvatar)
		asset(renamed, "cover", ids[0], oldCover)
		asset(names[1], "avatar", ids[1], "peer.png")
	}
	mediaFault(0, mediaBody("avatar", ids[0], "avatar-new.png"), "avatar-old.png", "cover.png")
	req(2, "PUT", "/api/profile/media", mediaBody("avatar", ids[0], "avatar-new.png"), 200)
	asset(renamed, "avatar", ids[0], "avatar-new.png")
	asset(renamed, "cover", ids[0], "cover.png")
	mediaFault(2, mediaBody("cover", ids[0], ""), "avatar-new.png", "cover.png")
	req(0, "PUT", "/api/profile/media", mediaBody("cover", ids[0], ""), 200)
	asset(renamed, "avatar", ids[0], "avatar-new.png")
	asset(renamed, "cover", ids[0], "")
	asset(names[1], "avatar", ids[1], "peer.png")
	priorMedia := snapshot()
	priorViews := views(renamed)
	headBefore := heads.Load()
	req(2, "PUT", "/api/profile/media", mediaBody("avatar", ids[1], "peer.png"), 400)
	if heads.Load() != headBefore || snapshot() != priorMedia || views(renamed) != priorViews || deletes.Load() != 0 {
		t.Fatal("foreign reference reached storage or changed state")
	}
	if priorViews[0] != priorViews[1] {
		t.Fatal("devices disagree on profile media")
	}
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	if snapshot() != priorMedia || views(renamed) != priorViews || deletes.Load() != 0 {
		t.Fatal("migration replay changed media or sessions")
	}
	asset(renamed, "avatar", ids[0], "avatar-new.png")
	asset(renamed, "cover", ids[0], "")
	asset(names[1], "avatar", ids[1], "peer.png")
}
