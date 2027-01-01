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
	"chatnet/internal/onesignalx"
	"github.com/redis/go-redis/v9"
)

func TestStickerSlugValidation(t *testing.T) {
	valid := []string{"sovi-hi", "meme-brain-lag", "pack_1", "a"}
	for _, s := range valid {
		if !stickerSlugPattern.MatchString(s) {
			t.Errorf("expected valid slug %q", s)
		}
	}
	invalid := []string{"", "../etc/passwd", "Bad Upper", "slug with space", "a/b", "x?y=1"}
	for _, s := range invalid {
		if stickerSlugPattern.MatchString(s) {
			t.Errorf("expected invalid slug %q", s)
		}
	}
}

func TestStickerFavoriteRejectsInvalidSlug(t *testing.T) {
	s := &server{jwtSecret: contractSecret}
	token, err := authx.Sign(contractSecret, 1, "test", "Test User", "sess-1")
	if err != nil {
		t.Fatal(err)
	}
	mux := http.NewServeMux()
	mux.Handle("PUT /api/stickers/favorites/{slug}", authx.Middleware(contractSecret, http.HandlerFunc(s.setStickerFavorite)))
	mux.Handle("DELETE /api/stickers/favorites/{slug}", authx.Middleware(contractSecret, http.HandlerFunc(s.deleteStickerFavorite)))
	for _, method := range []string{http.MethodPut, http.MethodDelete} {
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(method, "/api/stickers/favorites/BAD!SLUG", nil)
		req.Header.Set("Authorization", "Bearer "+token)
		mux.ServeHTTP(rec, req)
		if rec.Code != http.StatusBadRequest {
			t.Fatalf("%s invalid slug: got %d, want 400", method, rec.Code)
		}
	}
}

func TestDecodeLabelMap(t *testing.T) {
	got := decodeLabelMap([]byte(`{"vi":"Chào nhé","en":"Wave hello"}`))
	if got["vi"] != "Chào nhé" || got["en"] != "Wave hello" {
		t.Fatalf("unexpected label map: %#v", got)
	}
	empty := decodeLabelMap([]byte(`not-json`))
	if len(empty) != 0 {
		t.Fatalf("expected empty map on invalid json, got %#v", empty)
	}
}

func TestRankStickerSuggestions(t *testing.T) {
	items := []catalogSticker{
		{Slug: "sovi-hi", Labels: map[string]string{"vi": "Chào nhé"}, SuggestPhrases: "chao,hello,hi"},
		{Slug: "daily-hungry", Labels: map[string]string{"vi": "Đói bụng quá"}, SuggestPhrases: "doi,doi bung,an gi"},
		{Slug: "work-lunch", Labels: map[string]string{"vi": "Cơm trưa nào"}, SuggestPhrases: "com trua,an trua"},
		{Slug: "work-payday", Labels: map[string]string{"vi": "Lương về rồi!"}, SuggestPhrases: "luong,luong ve,ting ting", Favorite: true},
		{Slug: "cat-04-blank", Labels: map[string]string{"vi": "Não trống rỗng"}, SuggestPhrases: "nao trong rong,mat ket noi,disconnected"},
	}
	got := rankStickerSuggestions(items, "tối nay đói bụng quá", 4)
	if len(got) == 0 || got[0].Slug != "daily-hungry" {
		t.Fatalf("expected daily-hungry first, got %#v", got)
	}
	pay := rankStickerSuggestions(items, "lương về", 4)
	if len(pay) == 0 || pay[0].Slug != "work-payday" {
		t.Fatalf("expected work-payday first, got %#v", pay)
	}
	cat := rankStickerSuggestions(items, "não trống rỗng rồi", 4)
	if len(cat) == 0 || cat[0].Slug != "cat-04-blank" {
		t.Fatalf("expected cat-04-blank first, got %#v", cat)
	}
	if empty := rankStickerSuggestions(items, "   ", 4); len(empty) != 0 {
		t.Fatalf("expected empty result for blank query, got %#v", empty)
	}
	for _, query := range []string{"em đang ở nhà", "cho mình hỏi", "doi", "hungr", "/hello", "xyz"} {
		if got := rankStickerSuggestions(items, query, 4); len(got) != 0 {
			t.Errorf("unexpected suggestions for %q: %#v", query, got)
		}
	}
}

func TestStickerMessageFingerprint(t *testing.T) {
	base := messageRequestFingerprint(1, "sovi-hi", nil, nil)
	if withMessageKindFingerprint(base, "") != base || withMessageKindFingerprint(base, "text") != base {
		t.Fatal("ordinary message fingerprint changed")
	}
	if withMessageKindFingerprint(base, "sticker") == base ||
		withMessageKindFingerprint(base, "sticker_vi") == withMessageKindFingerprint(base, "sticker") {
		t.Fatal("text and sticker variants must have different fingerprints")
	}
}

func TestStickerMessageIntegration(t *testing.T) {
	addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if addr == "" {
		t.Skip("disposable Redis required")
	}
	db := newChatVolumeFixturePool(t, nil)
	ctx := context.Background()
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	s := &server{db: db, redis: rdb, push: onesignalx.New("", "")}
	var users [3]int64
	for i := range users {
		name := fmt.Sprintf("sticker_user_%d", i)
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
			VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
	}
	var room int64
	if err := db.QueryRow(ctx, `INSERT INTO conversations(type,direct_key,created_by)
		VALUES('direct',$1,$2) RETURNING id`, directKey(users[0], users[1]), users[0]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	for _, user := range users[:2] {
		if _, err := db.Exec(ctx, "INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2)", room, user); err != nil {
			t.Fatal(err)
		}
	}
	send := func(user int64, body string) (int, message) {
		t.Helper()
		token, err := authx.Sign("test", user, "tester", "Tester")
		if err != nil {
			t.Fatal(err)
		}
		req := httptest.NewRequest(http.MethodPost, fmt.Sprintf("/api/conversations/%d/messages", room), strings.NewReader(body))
		req.SetPathValue("id", fmt.Sprint(room))
		req.Header.Set("Authorization", "Bearer "+token)
		rec := httptest.NewRecorder()
		authx.Middleware("test", http.HandlerFunc(s.createMessage)).ServeHTTP(rec, req)
		var result message
		_ = json.Unmarshal(rec.Body.Bytes(), &result)
		return rec.Code, result
	}
	const body = `{"clientId":"sticker-001","kind":"sticker_vi","text":"sovi-hi","attachments":[]}`
	status, original := send(users[0], body)
	if status != http.StatusCreated || original.Kind != "sticker_vi" || original.Text != "sovi-hi" || len(original.Attachments) != 0 {
		t.Fatalf("sticker send: %d %+v", status, original)
	}
	if status, replay := send(users[0], body); status != http.StatusOK || replay.ID != original.ID {
		t.Fatalf("sticker retry: %d %+v", status, replay)
	}
	if status, _ := send(users[0], `{"clientId":"sticker-001","text":"sovi-hi"}`); status != http.StatusConflict {
		t.Fatalf("kind collision: %d", status)
	}
	if status, _ := send(users[0], `{"kind":"sticker","text":"unknown-sticker"}`); status != http.StatusBadRequest {
		t.Fatalf("unknown sticker: %d", status)
	}
	if status, _ := send(users[2], body); status != http.StatusForbidden {
		t.Fatalf("non-member send: %d", status)
	}
	loaded, err := s.loadMessage(ctx, original.ID, users[1])
	if err != nil || loaded.Kind != original.Kind || loaded.Text != original.Text {
		t.Fatalf("sticker history: %+v %v", loaded, err)
	}
	token, err := authx.Sign("test", users[1], "tester", "Tester")
	if err != nil {
		t.Fatal(err)
	}
	req := httptest.NewRequest(http.MethodGet, fmt.Sprintf("/api/conversations?id=%d", room), nil)
	req.Header.Set("Authorization", "Bearer "+token)
	rec := httptest.NewRecorder()
	authx.Middleware("test", http.HandlerFunc(s.listConversations)).ServeHTTP(rec, req)
	var rooms []conversation
	if rec.Code != http.StatusOK || json.Unmarshal(rec.Body.Bytes(), &rooms) != nil || len(rooms) != 1 || rooms[0].LastMessage != "[Sticker]" {
		t.Fatalf("sticker conversation preview: HTTP %d, %+v", rec.Code, rooms)
	}
	forward := fmt.Sprintf(`{"clientId":"sticker-forward","forwarded":true,"forwardSourceMessageId":%d}`, original.ID)
	if status, copied := send(users[0], forward); status != http.StatusCreated || copied.Kind != original.Kind || copied.Text != original.Text {
		t.Fatalf("sticker forward: %d %+v", status, copied)
	}
	reply := fmt.Sprintf(`{"clientId":"sticker-reply","text":"hello","replyToMessageId":%d}`, original.ID)
	status, quoted := send(users[0], reply)
	if status != http.StatusCreated || quoted.ReplyToText != "[Sticker]" {
		t.Fatalf("sticker reply: %d %+v", status, quoted)
	}
	quoted, err = s.loadMessage(ctx, quoted.ID, users[1])
	if err != nil || quoted.ReplyToText != "[Sticker]" {
		t.Fatalf("sticker reply history: %+v %v", quoted, err)
	}
}

func TestStickerFavoritesCollectionLifecycle(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	db := newChatVolumeFixturePool(t, nil)
	var userID, packID int64
	if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
		VALUES('sticker-fixture@example.invalid','sticker_fixture','!','Sticker Fixture') RETURNING id`).Scan(&userID); err != nil {
		t.Fatal(err)
	}
	if err := db.QueryRow(ctx, `INSERT INTO sticker_packs(slug,name_json,cover_url)
		VALUES('fixture-pack','{"en":"Fixture"}','/fixture/cover.webp') RETURNING id`).Scan(&packID); err != nil {
		t.Fatal(err)
	}
	if _, err := db.Exec(ctx, `INSERT INTO stickers(pack_id,slug,kind,image_url,labels_json,sort_order)
		SELECT $1,'fixture-favorite-'||i,'sticker','/fixture/sticker.webp','{"en":"Fixture"}',i
		FROM generate_series(1,201) i`, packID); err != nil {
		t.Fatal(err)
	}
	if _, err := db.Exec(ctx, `INSERT INTO user_sticker_favorites(user_id,sticker_id,created_at)
		SELECT $1,id,TIMESTAMPTZ '2020-01-01 00:00:00+00' + sort_order * interval '1 second'
		FROM stickers WHERE pack_id=$2 AND sort_order<=199`, userID, packID); err != nil {
		t.Fatal(err)
	}

	s := &server{db: db}
	mux := http.NewServeMux()
	const path = "/api/stickers/favorites"
	mux.Handle("GET "+path, authx.Middleware(contractSecret, http.HandlerFunc(s.listStickerFavorites)))
	mux.Handle("PUT "+path+"/{slug}", authx.Middleware(contractSecret, http.HandlerFunc(s.setStickerFavorite)))
	mux.Handle("DELETE "+path+"/{slug}", authx.Middleware(contractSecret, http.HandlerFunc(s.deleteStickerFavorite)))
	var tokens [2]string
	for i := range tokens {
		var err error
		tokens[i], err = authx.Sign(contractSecret, userID, "sticker_fixture", "Sticker Fixture", fmt.Sprintf("fixture-session-%d", i))
		if err != nil {
			t.Fatal(err)
		}
	}
	slug := func(i int) string { return fmt.Sprintf("fixture-favorite-%d", i) }
	call := func(device int, method, suffix string, status int) []byte {
		t.Helper()
		req := httptest.NewRequest(method, path+suffix, nil)
		req.Header.Set("Authorization", "Bearer "+tokens[device])
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != status {
			t.Fatalf("%s %s: got %d want %d: %s", method, suffix, rec.Code, status, rec.Body.String())
		}
		if status == http.StatusOK && rec.Header().Get("Cache-Control") != "no-store" {
			t.Fatal("favorite response must not be cached")
		}
		return rec.Body.Bytes()
	}
	change := func(device int, method string, i int, favorite bool) {
		t.Helper()
		var got struct {
			Slug     string `json:"slug"`
			Favorite *bool  `json:"favorite"`
		}
		if err := json.Unmarshal(call(device, method, "/"+slug(i), http.StatusOK), &got); err != nil || got.Slug != slug(i) || got.Favorite == nil || *got.Favorite != favorite {
			t.Fatalf("unexpected favorite response: %+v, %v", got, err)
		}
	}
	expected := make([]string, 199)
	for i := range expected {
		expected[i] = slug(199 - i)
	}
	check := func(device int) {
		t.Helper()
		var got struct {
			Slugs []string `json:"slugs"`
		}
		if err := json.Unmarshal(call(device, http.MethodGet, "", http.StatusOK), &got); err != nil || !slices.Equal(got.Slugs, expected) {
			t.Fatalf("favorite list does not match expected order/count: got %d want %d, decode=%v", len(got.Slugs), len(expected), err)
		}
		var count int
		if err := db.QueryRow(ctx, "SELECT count(*) FROM user_sticker_favorites WHERE user_id=$1", userID).Scan(&count); err != nil || count != len(expected) {
			t.Fatalf("stored count=%d want %d: %v", count, len(expected), err)
		}
	}
	snapshot := func() string {
		t.Helper()
		var value string
		if err := db.QueryRow(ctx, `SELECT COALESCE(jsonb_agg(jsonb_build_array(sticker_id,created_at) ORDER BY sticker_id),'[]'::jsonb)::text
			FROM user_sticker_favorites WHERE user_id=$1`, userID).Scan(&value); err != nil {
			t.Fatal(err)
		}
		return value
	}

	check(0)
	change(0, http.MethodPut, 200, true)
	expected = append([]string{slug(200)}, expected...)
	check(1)
	atCap := snapshot()
	change(1, http.MethodPut, 1, true)
	call(0, http.MethodPut, "/"+slug(201), http.StatusBadRequest)
	check(0)
	if snapshot() != atCap {
		t.Fatal("retry or rejected addition changed favorites")
	}
	change(1, http.MethodDelete, 1, false)
	expected = expected[:len(expected)-1]
	check(0)
	afterDelete := snapshot()
	change(0, http.MethodDelete, 1, false)
	if snapshot() != afterDelete {
		t.Fatal("repeated deletion changed favorites")
	}
	change(0, http.MethodPut, 201, true)
	expected = append([]string{slug(201)}, expected...)
	check(1)
	beforeMigration := snapshot()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	check(0)
	check(1)
	if snapshot() != beforeMigration {
		t.Fatal("migration replay changed favorite IDs or timestamps")
	}
}
