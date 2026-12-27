package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"context"
	"encoding/json"
	"fmt"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"
)

func TestCategoryValidation(t *testing.T) {
	for _, c := range []conversationCategory{{Name: "", Color: "blue"}, {Name: strings.Repeat("ế", 41), Color: "blue"}, {Name: "Gia\nđình", Color: "blue"}, {Name: "Gia đình", Color: "#ffffff"}} {
		if validCategory(c) {
			t.Fatalf("accepted invalid category: %+v", c)
		}
	}
	if !validCategory(conversationCategory{Name: "Gia đình", Color: "indigo"}) {
		t.Fatal("Vietnamese name rejected")
	}
}
func TestConversationCategoriesIntegration(t *testing.T) {
	url := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if url == "" {
		t.Skip("local test database required")
	}
	ctx := context.Background()
	db, err := pgxpool.New(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	// The additive migration must be safe to run twice.
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	users := make([]int64, 3)
	tokens := make([]string, 3)
	for i := range users {
		name := fmt.Sprintf("category_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!','Category Test') RETURNING id", name+"@example.invalid", name).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(ctx, "DELETE FROM users WHERE id=$1", users[i])
		// This CRUD fixture starts empty; default initialization has separate coverage.
		if _, err = db.Exec(ctx, "DELETE FROM conversation_categories WHERE user_id=$1", users[i]); err != nil {
			t.Fatal(err)
		}
		tokens[i], _ = authx.Sign("test", users[i], name, "Category Test")
	}
	s := &server{db: db}
	var rdb *redis.Client
	if addr := os.Getenv("CHATNET_TEST_REDIS_ADDR"); addr != "" {
		rdb = redis.NewClient(&redis.Options{Addr: addr})
		defer rdb.Close()
		if err := rdb.Ping(ctx).Err(); err != nil {
			t.Fatal(err)
		}
	} else {
		t.Log("category realtime assertions NOT RUN: isolated Redis unavailable")
	}
	mux := http.NewServeMux()
	routes := map[string]http.HandlerFunc{
		"GET /api/conversation-categories":                 s.listCategories,
		"POST /api/conversation-categories":                s.saveCategory,
		"PUT /api/conversation-categories/{categoryId}":    s.saveCategory,
		"DELETE /api/conversation-categories/{categoryId}": s.deleteCategory,
		"PUT /api/conversations/{id}/category":             s.assignCategory,
		"GET /api/conversations":                           s.listConversations,
	}
	for pattern, handler := range routes {
		mux.Handle(pattern, authx.Middleware("test", handler))
	}
	call := func(user int, method, path, body string, want int) []byte {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body))
		if user >= 0 {
			req.Header.Set("Authorization", "Bearer "+tokens[user])
		}
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != want {
			t.Fatalf("%s %s got %d want %d: %s", method, path, rec.Code, want, rec.Body.String())
		}
		return rec.Body.Bytes()
	}
	create := func(user int, name string) conversationCategory {
		t.Helper()
		var c conversationCategory
		json.Unmarshal(call(user, "POST", "/api/conversation-categories", fmt.Sprintf(`{"name":%q,"color":"blue"}`, name), 201), &c)
		return c
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'categories',(SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY id),'[]') FROM conversation_categories c WHERE user_id=ANY($1::bigint[])),
 'assignments',(SELECT COALESCE(jsonb_agg(to_jsonb(a) ORDER BY user_id,conversation_id),'[]') FROM conversation_category_assignments a WHERE user_id=ANY($1::bigint[])),
 'members',(SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY user_id,conversation_id),'[]') FROM conversation_members m WHERE user_id=ANY($1::bigint[])))::text`, users).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	withEvents := func(want *realtimeEvent, attempt func()) {
		t.Helper()
		if rdb == nil {
			attempt()
			return
		}
		wait, stop := context.WithTimeout(ctx, 3*time.Second)
		defer stop()
		channels := []string{userChannel(users[0]), userChannel(users[1]), userChannel(users[2])}
		sub := rdb.Subscribe(wait, channels...)
		defer sub.Close()
		for range channels {
			if _, err := sub.Receive(wait); err != nil {
				t.Fatal(err)
			}
		}
		s.redis = rdb
		defer func() { s.redis = nil }()
		attempt()
		marker := "category-fixture-" + uuid.NewString()
		if n, err := rdb.Publish(wait, channels[0], marker).Result(); err != nil || n != 1 {
			t.Fatal("category marker", n, err)
		}
		seen := false
		for {
			msg, err := sub.ReceiveMessage(wait)
			if err != nil {
				t.Fatal(err)
			}
			if msg.Channel == channels[0] && msg.Payload == marker {
				break
			}
			var v realtimeEvent
			if want == nil || seen || msg.Channel != channels[0] || json.Unmarshal([]byte(msg.Payload), &v) != nil || v.Type != want.Type || v.ConversationID != want.ConversationID || (v.CategoryID == nil) != (want.CategoryID == nil) || (v.CategoryID != nil && *v.CategoryID != *want.CategoryID) {
				t.Fatal("unexpected or duplicate category event")
			}
			seen = true
		}
		if seen != (want != nil) {
			t.Fatal("category event missing")
		}
	}
	failCommit := func(table, event, predicate, method, path, body string) {
		t.Helper()
		before := snapshot()
		exec := func(q string) {
			t.Helper()
			if _, err := db.Exec(ctx, q); err != nil {
				t.Fatal(err)
			}
		}
		name := fmt.Sprintf("fixture_category_commit_%d", users[0])
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture category commit fault'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", name, event, table, predicate, name))
		defer exec("DROP TRIGGER " + name + " ON " + table)
		withEvents(nil, func() { call(0, method, path, body, 500) })
		if snapshot() != before {
			t.Fatal("failed category mutation changed durable state", table, event)
		}
	}
	call(-1, "GET", "/api/conversation-categories", "", 401)
	failCommit("conversation_categories", "INSERT", fmt.Sprintf("NEW.user_id=%d", users[0]), "POST", "/api/conversation-categories", `{"name":"Gia đình","color":"blue"}`)
	var cat conversationCategory
	withEvents(&realtimeEvent{Type: "category.updated"}, func() { cat = create(0, "Gia đình") })
	other := create(1, "Công việc")
	call(0, "POST", "/api/conversation-categories", `{"name":"gia đình","color":"blue"}`, 409)
	call(0, "POST", "/api/conversation-categories", `{"name":"   ","color":"blue"}`, 400)
	call(1, "PUT", fmt.Sprintf("/api/conversation-categories/%d", cat.ID), `{"name":"Hack","color":"blue"}`, 404)
	call(1, "DELETE", fmt.Sprintf("/api/conversation-categories/%d", cat.ID), "", 404)
	var own []conversationCategory
	json.Unmarshal(call(1, "GET", "/api/conversation-categories", "", 200), &own)
	if len(own) != 1 || own[0].ID != other.ID {
		t.Fatal("category leaked across accounts")
	}
	ids := []int64{}
	for i := 0; i < 28; i++ {
		var id int64
		if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group',$1,$2) RETURNING id", fmt.Sprintf("Category group %d", i), users[0]).Scan(&id); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(ctx, "DELETE FROM conversations WHERE id=$1", id)
		for _, u := range users[:2] {
			if _, err = db.Exec(ctx, "INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2)", id, u); err != nil {
				t.Fatal(err)
			}
		}
		ids = append(ids, id)
		assignment := fmt.Sprintf("/api/conversations/%d/category", id)
		body := fmt.Sprintf(`{"categoryId":%d}`, cat.ID)
		if i == 0 {
			failCommit("conversation_category_assignments", "INSERT", fmt.Sprintf("NEW.user_id=%d AND NEW.conversation_id=%d", users[0], id), "PUT", assignment, body)
			withEvents(&realtimeEvent{Type: "category.updated", ConversationID: id, CategoryID: &cat.ID}, func() { call(0, "PUT", assignment, body, 200) })
		} else {
			call(0, "PUT", assignment, body, 200)
		}
	}
	path := fmt.Sprintf("/api/conversations/%d/category", ids[0])
	call(2, "PUT", path, fmt.Sprintf(`{"categoryId":%d}`, cat.ID), 404)
	call(1, "PUT", path, fmt.Sprintf(`{"categoryId":%d}`, cat.ID), 404)
	call(1, "PUT", path, fmt.Sprintf(`{"categoryId":%d}`, other.ID), 200)
	var page []conversation
	json.Unmarshal(call(0, "GET", fmt.Sprintf("/api/conversations?category=%d&limit=25", cat.ID), "", 200), &page)
	if len(page) != 25 {
		t.Fatalf("first filtered page: %d", len(page))
	}
	for _, c := range page {
		if c.CategoryID == nil || *c.CategoryID != cat.ID {
			t.Fatal("missing own category")
		}
	}
	json.Unmarshal(call(0, "GET", fmt.Sprintf("/api/conversations?category=%d&limit=25&offset=25", cat.ID), "", 200), &page)
	if len(page) != 3 {
		t.Fatalf("second filtered page: %d", len(page))
	}
	json.Unmarshal(call(1, "GET", fmt.Sprintf("/api/conversations?category=%d&limit=25", cat.ID), "", 200), &page)
	if len(page) != 0 {
		t.Fatal("foreign category results leaked")
	}
	call(0, "GET", "/api/conversations?category=-2&limit=25", "", 400)
	failCommit("conversation_category_assignments", "DELETE", fmt.Sprintf("OLD.user_id=%d AND OLD.conversation_id=%d", users[0], ids[0]), "PUT", path, `{"categoryId":null}`)
	withEvents(&realtimeEvent{Type: "category.updated", ConversationID: ids[0]}, func() { call(0, "PUT", path, `{"categoryId":null}`, 200) })
	json.Unmarshal(call(0, "GET", "/api/conversations?category=0&limit=25", "", 200), &page)
	if len(page) != 1 || page[0].ID != ids[0] {
		t.Fatal("unclassified filter incorrect")
	}

	// Blocked direct chats remain readable in their assigned category; mutations stay denied.
	var direct int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,created_by) VALUES('direct',$1) RETURNING id", users[0]).Scan(&direct); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(ctx, "DELETE FROM conversations WHERE id=$1", direct)
	for _, u := range users[:2] {
		if _, err = db.Exec(ctx, "INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2)", direct, u); err != nil {
			t.Fatal(err)
		}
	}
	directPath := fmt.Sprintf("/api/conversations/%d/category", direct)
	call(0, "PUT", directPath, fmt.Sprintf(`{"categoryId":%d}`, cat.ID), 200)
	for _, pair := range [][2]int64{{users[0], users[1]}, {users[1], users[0]}} {
		if _, err = db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1]); err != nil {
			t.Fatal(err)
		}
		call(0, "PUT", directPath, `{"categoryId":null}`, 403)
		var blocked []conversation
		json.Unmarshal(call(0, "GET", fmt.Sprintf("/api/conversations?category=%d&limit=100", cat.ID), "", 200), &blocked)
		found := false
		for _, c := range blocked {
			if c.ID == direct {
				found = true
				if (pair[0] == users[0] && !c.BlockedByMe) ||
					(pair[0] == users[1] && !c.BlockedByOther) {
					t.Fatalf("blocked direct missing status in category: %+v", c)
				}
			}
		}
		if !found {
			t.Fatal("blocked direct missing from category")
		}
		db.Exec(ctx, "DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1])
	}
	db.Exec(ctx, "DELETE FROM conversations WHERE id=$1", direct)

	categoryPath := fmt.Sprintf("/api/conversation-categories/%d", cat.ID)
	failCommit("conversation_categories", "UPDATE", fmt.Sprintf("NEW.id=%d", cat.ID), "PUT", categoryPath, `{"name":"Người thân","color":"green"}`)
	withEvents(&realtimeEvent{Type: "category.updated"}, func() { call(0, "PUT", categoryPath, `{"name":"Người thân","color":"green"}`, 200) })
	failCommit("conversation_categories", "DELETE", fmt.Sprintf("OLD.id=%d", cat.ID), "DELETE", categoryPath, "")
	withEvents(&realtimeEvent{Type: "category.updated"}, func() { call(0, "DELETE", categoryPath, "", 200) })
	var remaining int
	db.QueryRow(ctx, "SELECT count(*) FROM conversation_category_assignments WHERE user_id=$1", users[0]).Scan(&remaining)
	if remaining != 0 {
		t.Fatal("category deletion did not clear own assignments")
	}
	db.QueryRow(ctx, "SELECT count(*) FROM conversation_category_assignments WHERE user_id=$1", users[1]).Scan(&remaining)
	if remaining != 1 {
		t.Fatal("category deletion affected someone else")
	}
	// Two requests competing for the last quota slot must serialize on the
	// account row, not both observe 49 and create a fiftieth category.
	for i := 0; i < 49; i++ {
		create(0, fmt.Sprintf("Quota %d", i))
	}
	categoryList := "/api/conversation-categories"
	otherBefore := string(call(1, "GET", categoryList, "", 200))
	raceCtx, stopRace := context.WithTimeout(ctx, 10*time.Second)
	defer stopRace()
	barrier, err := db.Begin(raceCtx)
	if err != nil {
		t.Fatal(err)
	}
	defer barrier.Rollback(raceCtx)
	var holder int
	if err = barrier.QueryRow(raceCtx, "SELECT pg_backend_pid()").Scan(&holder); err != nil {
		t.Fatal(err)
	}
	if _, err = barrier.Exec(raceCtx, "SELECT id FROM users WHERE id=$1 FOR UPDATE", users[0]); err != nil {
		t.Fatal(err)
	}
	var winner conversationCategory
	withEvents(&realtimeEvent{Type: "category.updated"}, func() {
		responses := make(chan *httptest.ResponseRecorder, 2)
		for _, name := range []string{"Quota race A", "Quota race B"} {
			go func(name string) {
				req := httptest.NewRequest("POST", categoryList, strings.NewReader(fmt.Sprintf(`{"name":%q,"color":"blue"}`, name))).WithContext(raceCtx)
				req.Header.Set("Authorization", "Bearer "+tokens[0])
				w := httptest.NewRecorder()
				mux.ServeHTTP(w, req)
				responses <- w
			}(name)
		}
		for {
			select {
			case w := <-responses:
				t.Fatalf("quota request bypassed account lock: %d", w.Code)
			default:
			}
			var waiters, direct int
			if err = db.QueryRow(raceCtx, `SELECT count(*),count(*) FILTER (WHERE $1::int=ANY(pg_blocking_pids(pid)))
 FROM pg_stat_activity WHERE query='SELECT id FROM users WHERE id=$1 FOR UPDATE' AND cardinality(pg_blocking_pids(pid))>0`, holder).Scan(&waiters, &direct); err != nil {
				t.Fatal(err)
			}
			if waiters == 2 && direct >= 1 {
				break
			}
			select {
			case <-raceCtx.Done():
				t.Fatal("two quota requests did not reach account lock")
			case <-time.After(5 * time.Millisecond):
			}
		}
		if err = barrier.Commit(raceCtx); err != nil {
			t.Fatal(err)
		}
		created, rejected := 0, 0
		for range 2 {
			select {
			case w := <-responses:
				switch w.Code {
				case 201:
					created++
					if json.Unmarshal(w.Body.Bytes(), &winner) != nil || winner.ID <= 0 || (winner.Name != "Quota race A" && winner.Name != "Quota race B") {
						t.Fatal("invalid quota winner")
					}
				case 409:
					rejected++
				default:
					t.Fatalf("quota race got %d", w.Code)
				}
			case <-raceCtx.Done():
				t.Fatal("quota race timed out")
			}
		}
		if created != 1 || rejected != 1 {
			t.Fatalf("quota race created=%d rejected=%d", created, rejected)
		}
	})
	var quota []conversationCategory
	if err = json.Unmarshal(call(0, "GET", categoryList, "", 200), &quota); err != nil || len(quota) != 50 {
		t.Fatal("quota list incorrect", len(quota), err)
	}
	names := map[string]int64{}
	for _, c := range quota {
		names[c.Name] = c.ID
	}
	for i := 0; i < 49; i++ {
		if names[fmt.Sprintf("Quota %d", i)] <= 0 {
			t.Fatal("quota race lost existing category", i)
		}
	}
	if names[winner.Name] != winner.ID || len(names) != 50 || string(call(1, "GET", categoryList, "", 200)) != otherBefore {
		t.Fatal("quota race changed other categories")
	}
	beforeReject := snapshot()
	withEvents(nil, func() { call(0, "POST", categoryList, `{"name":"Over quota","color":"blue"}`, 409) })
	if snapshot() != beforeReject {
		t.Fatal("quota rejection changed durable state")
	}
	// Deletion must win if it holds the row before assignment takes its
	// membership/category key-share lock. Prove real lock waits in both cases.
	raceDelete := func(actor int, category int64, deleteSQL, blockedQuery string, args ...any) {
		t.Helper()
		wait, stop := context.WithTimeout(ctx, 10*time.Second)
		defer stop()
		tx, err := db.Begin(wait)
		if err != nil {
			t.Fatal(err)
		}
		defer tx.Rollback(wait)
		var holder int
		if err = tx.QueryRow(wait, "SELECT pg_backend_pid()").Scan(&holder); err != nil {
			t.Fatal(err)
		}
		if tag, err := tx.Exec(wait, deleteSQL, args...); err != nil || tag.RowsAffected() != 1 {
			t.Fatal("fixture deletion", err)
		}
		withEvents(nil, func() {
			result := make(chan *httptest.ResponseRecorder, 1)
			go func() {
				req := httptest.NewRequest("PUT", path, strings.NewReader(fmt.Sprintf(`{"categoryId":%d}`, category))).WithContext(wait)
				req.Header.Set("Authorization", "Bearer "+tokens[actor])
				w := httptest.NewRecorder()
				mux.ServeHTTP(w, req)
				result <- w
			}()
			for {
				select {
				case w := <-result:
					t.Fatalf("assignment bypassed deletion lock: %d", w.Code)
				default:
				}
				var blocked bool
				if err = db.QueryRow(wait, `SELECT EXISTS(SELECT 1 FROM pg_stat_activity WHERE $1::int=ANY(pg_blocking_pids(pid)) AND query=$2)`, holder, blockedQuery).Scan(&blocked); err != nil {
					t.Fatal(err)
				}
				if blocked {
					break
				}
				select {
				case <-wait.Done():
					t.Fatal("assignment did not reach deletion lock")
				case <-time.After(5 * time.Millisecond):
				}
			}
			if err = tx.Commit(wait); err != nil {
				t.Fatal(err)
			}
			select {
			case w := <-result:
				if w.Code != 404 {
					t.Fatalf("assignment after deletion returned %d", w.Code)
				}
			case <-wait.Done():
				t.Fatal("assignment timed out")
			}
		})
	}
	// A category deleted before assignment must never be resurrected, and
	// the other member's categorized conversation must remain untouched.
	otherView := string(call(1, "GET", fmt.Sprintf("/api/conversations?category=%d&limit=25", other.ID), "", 200))
	raceDelete(0, winner.ID, "DELETE FROM conversation_categories WHERE id=$1 AND user_id=$2",
		"SELECT id FROM conversation_categories WHERE user_id=$1 AND id=$2 FOR KEY SHARE", winner.ID, users[0])
	var deleted, ownAssignments int
	if err = db.QueryRow(ctx, `SELECT (SELECT count(*) FROM conversation_categories WHERE user_id=$1 AND id=$2),
 (SELECT count(*) FROM conversation_category_assignments WHERE user_id=$1 AND conversation_id=$3)`, users[0], winner.ID, ids[0]).Scan(&deleted, &ownAssignments); err != nil || deleted != 0 || ownAssignments != 0 {
		t.Fatal("deleted category or assignment survived", deleted, ownAssignments, err)
	}
	if string(call(1, "GET", fmt.Sprintf("/api/conversations?category=%d&limit=25", other.ID), "", 200)) != otherView {
		t.Fatal("category delete affected another member")
	}
	// Removing membership also cascades its existing private assignment.
	ownCategories := string(call(0, "GET", categoryList, "", 200))
	raceDelete(1, other.ID, "DELETE FROM conversation_members WHERE user_id=$1 AND conversation_id=$2",
		"SELECT user_id FROM conversation_members WHERE conversation_id=$1 AND user_id=$2 FOR KEY SHARE", users[1], ids[0])
	call(1, "PUT", path, fmt.Sprintf(`{"categoryId":%d}`, other.ID), 404)
	var members, assignments int
	if err = db.QueryRow(ctx, `SELECT (SELECT count(*) FROM conversation_members WHERE user_id=$1 AND conversation_id=$2),
 (SELECT count(*) FROM conversation_category_assignments WHERE user_id=$1 AND conversation_id=$2)`, users[1], ids[0]).Scan(&members, &assignments); err != nil || members != 0 || assignments != 0 {
		t.Fatal("revoked membership or assignment survived", members, assignments, err)
	}
	if string(call(0, "GET", categoryList, "", 200)) != ownCategories || string(call(1, "GET", categoryList, "", 200)) != otherBefore {
		t.Fatal("membership deletion affected category definitions")
	}
}
