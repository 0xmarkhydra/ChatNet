package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"reflect"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestTravelStageValidation(t *testing.T) {
	place, post := "vn-01", int64(1)
	for _, tt := range []struct {
		stage travelStage
		want  bool
	}{
		{travelStage{Day: "2026-12-15", Note: "A trip"}, true},
		{travelStage{Day: "2026-02-30", Note: "bad date"}, false},
		{travelStage{Day: "2026-12-15", Note: " "}, false},
		{travelStage{Day: "2026-12-15", PlaceID: &place}, true},
		{travelStage{Day: "2026-12-15", PostID: &post}, true},
		{travelStage{Day: "2026-12-15", Note: strings.Repeat("旅", 2001)}, false},
		{travelStage{Day: "2026-12-15", Note: "a\x00b"}, false},
	} {
		if got := validTravelStage(tt.stage); got != tt.want {
			t.Errorf("validTravelStage(%+v)=%v want %v", tt.stage, got, tt.want)
		}
	}
}

func TestTravelCollectionsPrivacyIntegration(t *testing.T) {
	uri := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if uri == "" {
		t.Skip("set CHATNET_TEST_DATABASE_URL to a disposable PostgreSQL database")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, uri)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	names := []string{fmt.Sprintf("collection_%d_a", time.Now().UnixNano()), fmt.Sprintf("collection_%d_b", time.Now().UnixNano())}
	ids := make([]int64, 2)
	for i, name := range names {
		if err = db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'test',$2) RETURNING id`, name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
	}
	srv := &server{db: db}
	mux := http.NewServeMux()
	mux.HandleFunc("GET /api/feed/travel/passports/{username}/collections", srv.travelCollections)
	mux.HandleFunc("GET /api/feed/travel/passports/{username}/collections/{id}/items", srv.travelCollectionItems)
	mux.HandleFunc("PUT /api/feed/travel/me/collections/{id}", srv.travelCollectionWrite)
	mux.HandleFunc("DELETE /api/feed/travel/me/collections/{id}", srv.travelCollectionWrite)
	mux.HandleFunc("PUT /api/feed/travel/me/collections/{id}/items/{item}", srv.travelCollectionItemWrite)
	mux.HandleFunc("DELETE /api/feed/travel/me/collections/{id}/items/{item}", srv.travelCollectionItemWrite)
	mux.HandleFunc("GET /api/feed/travel/me/trips/{id}/stages", srv.travelStages)
	mux.HandleFunc("PUT /api/feed/travel/me/trips/{id}/stages/{item}", srv.travelStageWrite)
	mux.HandleFunc("DELETE /api/feed/travel/me/trips/{id}/stages/{item}", srv.travelStageWrite)
	mux.HandleFunc("PUT /api/feed/travel/me/trips/{id}", srv.putTravelTrip)
	mux.HandleFunc("GET /api/feed/travel/passports/{username}/journal", srv.travelNotes)
	mux.HandleFunc("PUT /api/feed/travel/me/journal/{id}", srv.travelNoteWrite)
	mux.HandleFunc("DELETE /api/feed/travel/me/journal/{id}", srv.travelNoteWrite)
	mux.HandleFunc("GET /api/feed/travel/me/trips/{id}/recaps", srv.travelRecaps)
	mux.HandleFunc("GET /api/feed/travel/me/trips/{id}/members", srv.travelMembers)
	mux.HandleFunc("PUT /api/feed/travel/me/trips/{id}/members/{username}", srv.travelMemberWrite)
	mux.HandleFunc("DELETE /api/feed/travel/me/trips/{id}/members/{username}", srv.travelMemberWrite)
	mux.HandleFunc("PUT /api/feed/travel/me/trips/{id}/members/{username}/editor", srv.travelStageEditorWrite)
	mux.HandleFunc("GET /api/feed/travel/me/invitations", srv.travelInvitations)
	mux.HandleFunc("PUT /api/feed/travel/me/invitations/{username}/{id}", srv.travelInvitationWrite)
	mux.HandleFunc("DELETE /api/feed/travel/me/invitations/{username}/{id}", srv.travelInvitationWrite)
	mux.HandleFunc("GET /api/feed/travel/shared/{username}/{id}/stages", srv.travelSharedStages)
	mux.HandleFunc("PUT /api/feed/travel/shared/{username}/{id}/stages/{item}", srv.travelSharedStageWrite)
	mux.HandleFunc("POST /api/posts", srv.create)
	handler := authx.Middleware("travel-collections-test", mux)
	request := func(actor int, method, path, body string, status int) string {
		t.Helper()
		token, e := authx.Sign("travel-collections-test", ids[actor], names[actor], names[actor])
		if e != nil {
			t.Fatal(e)
		}
		req := httptest.NewRequest(method, path, strings.NewReader(body))
		req.Header.Set("Authorization", "Bearer "+token)
		if method == "POST" {
			req.Header.Set("Idempotency-Key", "travel-recap-"+names[actor])
		}
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		if rec.Code != status {
			t.Fatalf("%s %s got %d want %d: %s", method, path, rec.Code, status, rec.Body.String())
		}
		return rec.Body.String()
	}
	const id = "65089e8a-3990-47b4-a044-6683992ec731"
	const item = "65089e8a-3990-47b4-a044-6683992ec732"
	const postItem = "65089e8a-3990-47b4-a044-6683992ec733"
	own := "/api/feed/travel/me/collections/" + id
	visitor := "/api/feed/travel/passports/" + names[0] + "/collections"
	read := visitor + "/" + id + "/items"
	checkCollection := func(raw, title, visibility string, count int64) {
		t.Helper()
		var got travelCollection
		want := travelCollection{ID: id, Title: title, Visibility: visibility, Shared: visibility == "public", PlaceCount: count, OwnerID: ids[0], OwnerUsername: names[0]}
		if err := json.Unmarshal([]byte(raw), &got); err != nil || !reflect.DeepEqual(got, want) {
			t.Fatal("collection metadata mismatch", err)
		}
	}
	checkCollection(request(0, "PUT", own, `{"title":"My places"}`, 200), "My places", "private", 0)
	if strings.Contains(request(1, "GET", visitor, "", 200), id) {
		t.Fatal("private collection leaked")
	}
	request(1, "GET", read, "", 404)
	request(0, "PUT", own+"/items/"+item, `{"placeId":"vn-01","postId":null}`, 204)
	request(0, "PUT", own+"/items/"+item, `{"placeId":"vn-01","postId":null}`, 204)
	request(1, "PUT", own+"/items/"+item, `{"placeId":"vn-01"}`, 404)
	var postID int64
	if err = db.QueryRow(ctx, `INSERT INTO posts(user_id,content,visibility) VALUES($1,'collection fixture','private') RETURNING id`, ids[0]).Scan(&postID); err != nil {
		t.Fatal(err)
	}
	body := fmt.Sprintf(`{"postId":%d,"placeId":null}`, postID)
	request(0, "PUT", own+"/items/"+postItem, body, 204)
	request(1, "DELETE", own+"/items/"+item, "", 204)
	placeID := "vn-01"
	placeEntry := travelCollectionItem{ID: item, PlaceID: &placeID, PlaceName: "Hà Nội"}
	postEntry := travelCollectionItem{ID: postItem, PostID: &postID}
	checkItems := func(raw string, expected ...travelCollectionItem) {
		t.Helper()
		var page struct {
			Items      []travelCollectionItem
			NextCursor *string
		}
		if err := json.Unmarshal([]byte(raw), &page); err != nil || page.NextCursor != nil || !reflect.DeepEqual(page.Items, expected) {
			t.Fatal("collection item identity, order or reference mismatch", err)
		}
	}
	checkItems(request(0, "GET", read, "", 200), placeEntry, postEntry)
	// A Unicode rename must not replace collection identity or its items.
	// Invalid edits leave the last accepted title and both references exact.
	originalItems := request(0, "GET", read, "", 200)
	checkItems(originalItems, placeEntry, postEntry)
	title := strings.Repeat("旅🌍", 60)
	rename := func(value string, status int) string {
		t.Helper()
		return request(0, "PUT", own, fmt.Sprintf(`{"title":%q,"shared":false}`, value), status)
	}
	checkCollection(rename("  "+title+"  ", 200), title, "private", 1)
	checkCollection(rename(title, 200), title, "private", 1)
	renamedList := request(0, "GET", visitor, "", 200)
	var collectionList struct {
		Collections []travelCollection
		NextCursor  *string
	}
	if err := json.Unmarshal([]byte(renamedList), &collectionList); err != nil || collectionList.NextCursor != nil || len(collectionList.Collections) != 1 {
		t.Fatal("collection list mismatch", err)
	}
	expectedCollection := travelCollection{ID: id, Title: title, Visibility: "private", PlaceCount: 1, OwnerID: ids[0], OwnerUsername: names[0]}
	if !reflect.DeepEqual(collectionList.Collections[0], expectedCollection) {
		t.Fatal("collection list differs from rename receipt")
	}
	for _, invalid := range []string{title + "旅", "　 "} {
		// JSON encoding preserves the ordinary input string and its limit.
		rename(invalid, 400)
		if request(0, "GET", visitor, "", 200) != renamedList || request(0, "GET", read, "", 200) != originalItems {
			t.Fatal("invalid collection title changed prior collection or items")
		}
	}
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	if request(0, "GET", visitor, "", 200) != renamedList || request(0, "GET", read, "", 200) != originalItems {
		t.Fatal("migration replay changed renamed collection or its items")
	}
	checkCollection(request(0, "PUT", own, `{"title":"My places","shared":true}`, 200), "My places", "public", 1)
	checkItems(request(1, "GET", read, "", 200), placeEntry)
	if _, err = db.Exec(ctx, "UPDATE posts SET visibility='public' WHERE id=$1", postID); err != nil {
		t.Fatal(err)
	}
	checkItems(request(1, "GET", read, "", 200), placeEntry, postEntry)
	if _, err = db.Exec(ctx, "UPDATE posts SET visibility='private' WHERE id=$1", postID); err != nil {
		t.Fatal(err)
	}
	checkItems(request(1, "GET", read, "", 200), placeEntry)
	request(0, "PUT", own, `{"title":"My places","shared":false}`, 200)
	request(1, "GET", read, "", 404)
	request(0, "PUT", own, `{"title":"My places","shared":true}`, 200)
	if _, err = db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[1], ids[0]); err != nil {
		t.Fatal(err)
	}
	request(1, "GET", read, "", 404)
	if strings.Contains(request(1, "GET", visitor, "", 200), id) {
		t.Fatal("blocked collection leaked")
	}
	trip := "/api/feed/travel/me/trips/" + id
	request(0, "PUT", trip, `{"title":"Trip","destination":"Hanoi","startDate":"2026-12-15","endDate":"2026-12-17","shared":true}`, 200)
	stage := trip + "/stages/" + item
	stageBody := `{"day":"2026-12-15","note":"Day one","placeId":"vn-01"}`
	request(0, "PUT", stage, stageBody, 204)
	request(0, "PUT", stage, stageBody, 204)
	request(0, "PUT", stage, `{"day":"2026-12-18","note":"Invalid date"}`, 404)
	request(1, "PUT", stage, stageBody, 404)
	request(1, "DELETE", stage, "", 204)
	if got := request(1, "GET", trip+"/stages", "", 200); strings.Contains(got, "Day one") {
		t.Fatal("private itinerary leaked")
	}
	if got := request(0, "GET", trip+"/stages", "", 200); !strings.Contains(got, "Day one") {
		t.Fatal("stage lost", got)
	}
	if _, err = db.Exec(ctx, "DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[1], ids[0]); err != nil {
		t.Fatal(err)
	}
	note := "/api/feed/travel/me/journal/" + item
	journal := "/api/feed/travel/passports/" + names[0] + "/journal"
	request(0, "PUT", note, `{"day":"2026-12-15","note":"Secret journal"}`, 204)
	if strings.Contains(request(1, "GET", journal, "", 200), "Secret journal") {
		t.Fatal("private note leaked")
	}
	request(0, "PUT", note, `{"day":"2026-12-15","note":"Secret journal","shared":true}`, 204)
	if !strings.Contains(request(1, "GET", journal, "", 200), "Secret journal") {
		t.Fatal("shared note missing")
	}
	request(0, "PUT", note, `{"day":"2026-12-15","note":"Secret journal","shared":false}`, 204)
	if strings.Contains(request(1, "GET", journal, "", 200), "Secret journal") {
		t.Fatal("revoked note leaked")
	}
	member := trip + "/members/" + names[1]
	invite := "/api/feed/travel/me/invitations/" + names[0] + "/" + id
	shared := "/api/feed/travel/shared/" + names[0] + "/" + id + "/stages"
	request(1, "GET", shared, "", 404)
	request(0, "PUT", member, "{}", 204)
	if !strings.Contains(request(1, "GET", "/api/feed/travel/me/invitations", "", 200), id) {
		t.Fatal("invitation missing")
	}
	request(1, "GET", shared, "", 404)
	request(1, "PUT", invite, "{}", 204)
	var page struct {
		Stages []travelStage `json:"stages"`
	}
	if err = json.Unmarshal([]byte(request(1, "GET", shared, "", 200)), &page); err != nil || len(page.Stages) != 1 {
		t.Fatal("shared stage missing", err)
	}
	version := page.Stages[0].Version
	edit := fmt.Sprintf(`{"day":"2026-12-16","note":"Edited together","placeId":"vn-01","version":%d}`, version)
	request(1, "PUT", shared+"/"+item, edit, 403)
	request(0, "PUT", member+"/editor", `{"canEdit":true}`, 200)
	request(1, "PUT", shared+"/"+item, edit, 204)
	request(1, "PUT", shared+"/"+item, edit, 409)
	request(0, "PUT", stage, fmt.Sprintf(`{"day":"2026-12-15","note":"Old copy","version":%d}`, version), 409)
	if !strings.Contains(request(0, "GET", trip+"/stages", "", 200), "Edited together") {
		t.Fatal("collaboration not visible")
	}
	request(0, "DELETE", member, "", 204)
	request(1, "GET", shared, "", 404)
	request(1, "PUT", shared+"/"+item, edit, 404)
	// Recap goes through the real Feed create handler and receipt transaction.
	recap := fmt.Sprintf(`{"travelTripId":%q,"content":"My recap","visibility":"private","attachments":[]}`, id)
	first := request(0, "POST", "/api/posts", recap, 201)
	again := request(0, "POST", "/api/posts", recap, 201)
	var a, b post
	if json.Unmarshal([]byte(first), &a) != nil || json.Unmarshal([]byte(again), &b) != nil || a.ID <= 0 || a.Content != "My recap" || a.Author != names[0] || a.AuthorDisplayName != names[0] || a.Visibility != "private" || a.CreatedAt.IsZero() || b.ID != a.ID || b.Content != a.Content || b.Author != a.Author || b.AuthorDisplayName != a.AuthorDisplayName || b.Visibility != a.Visibility || !b.CreatedAt.Equal(a.CreatedAt) || !b.UpdatedAt.Equal(a.UpdatedAt) {
		t.Fatal("recap replay changed durable post")
	}
	var recaps []int64
	if err := json.Unmarshal([]byte(request(0, "GET", trip+"/recaps", "", 200)), &recaps); err != nil || len(recaps) != 1 || recaps[0] != a.ID {
		t.Fatal("recap link missing or duplicated", err)
	}
	if strings.Contains(request(1, "GET", trip+"/recaps", "", 200), fmt.Sprint(a.ID)) {
		t.Fatal("private recap leaked")
	}
	request(0, "DELETE", note, "", 204)
	// An old client cannot silently delete a stage edited by someone else.
	request(0, "DELETE", stage, "", 409)
	if err = json.Unmarshal([]byte(request(0, "GET", trip+"/stages", "", 200)), &page); err != nil || len(page.Stages) != 1 {
		t.Fatal("latest stage unavailable", err)
	}
	request(0, "DELETE", stage+fmt.Sprintf("?version=%d", page.Stages[0].Version), "", 204)
	request(0, "DELETE", own, "", 204)
	request(0, "GET", read, "", 404)
}
