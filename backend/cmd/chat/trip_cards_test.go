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
	"github.com/redis/go-redis/v9"
)

func TestTripCardsIntegration(t *testing.T) {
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
	var ids [5]int64
	var tokens [5]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("tripcard_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign("trip-card", ids[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	const trip = "00000000-0000-4000-8000-000000000096"
	const secondTrip = "00000000-0000-4000-8000-000000000097"
	exec("INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date,shared) VALUES($1,$2::uuid,'Fixture trip','private destination','2026-12-24','2026-12-27',TRUE),($1,$3::uuid,'Second fixture','private location','2026-12-24','2026-12-27',TRUE)", ids[0], trip, secondTrip)
	exec("INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) VALUES($1,$2::uuid,$3,TRUE),($1,$2::uuid,$4,FALSE)", ids[0], trip, ids[1], ids[3])
	exec("INSERT INTO travel_trip_stages(user_id,trip_id,id,day,note,starts_at,name,done) VALUES($1,$2::uuid,'00000000-0000-4000-8000-000000000098','2026-12-24','secret itinerary','07:45','private stage name',TRUE)", ids[0], trip)
	var room int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','trip card fixture',$1) RETURNING id", ids[0]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	for i := 0; i < 4; i++ {
		role := "member"
		if i == 0 {
			role = "owner"
		}
		exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,$3)", room, ids[i], role)
	}
	s := &server{db: db, redis: rdb}
	mux := http.NewServeMux()
	for route, h := range map[string]http.HandlerFunc{"POST /api/conversations/{id}/trip-cards": s.createTripCard, "GET /api/messages/{id}/trip-card": s.getTripCard, "GET /api/conversations/{id}/messages": s.listMessages} {
		mux.Handle(route, authx.Middleware("trip-card", h))
	}
	call := func(actor int, method, path, body string, code int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != code {
			t.Fatalf("%s %s: %d want %d %s", method, path, w.Code, code, w.Body.String())
		}
		if strings.Contains(w.Body.String(), "secret itinerary") {
			t.Fatal("private stage leaked in card")
		}
		return w.Body.Bytes()
	}
	base := fmt.Sprintf("/api/conversations/%d/trip-cards", room)
	input := fmt.Sprintf(`{"ownerId":%d,"tripId":%q,"clientId":"trip"}`, ids[0], trip)
	call(4, "POST", base, input, 403)
	call(2, "POST", base, input, 404)
	call(3, "POST", base, input, 404)
	var msg, rep, memberMsg message
	if err = json.Unmarshal(call(0, "POST", base, input, 201), &msg); err != nil || msg.Kind != "trip_card" || msg.ID == 0 {
		t.Fatal(msg, err)
	}
	if err = json.Unmarshal(call(0, "POST", base, input, 200), &rep); err != nil || rep.ID != msg.ID {
		t.Fatal("duplicate retry", rep, err)
	}
	call(0, "POST", base, fmt.Sprintf(`{"ownerId":%d,"tripId":%q,"clientId":"trip"}`, ids[0], secondTrip), 409)
	if err = json.Unmarshal(call(1, "POST", base, input, 201), &memberMsg); err != nil || memberMsg.ID == msg.ID {
		t.Fatal("accepted member cannot share", memberMsg, err)
	}
	var payload []byte
	if err = db.QueryRow(ctx, "SELECT payload FROM message_structured_data WHERE message_id=$1", msg.ID).Scan(&payload); err != nil {
		t.Fatal(err)
	}
	var p map[string]any
	if err = json.Unmarshal(payload, &p); err != nil || len(p) != 2 || int64(p["ownerId"].(float64)) != ids[0] || p["tripId"] != trip {
		t.Fatal("unexpected card payload", p, err)
	}
	path := fmt.Sprintf("/api/messages/%d/trip-card", msg.ID)
	read := func(actor int) tripCardState {
		t.Helper()
		var x tripCardState
		if e := json.Unmarshal(call(actor, "GET", path, "", 200), &x); e != nil {
			t.Fatal(e)
		}
		return x
	}
	owner := read(0)
	member := read(1)
	if !owner.Available || !owner.CanViewItinerary || !owner.CanInvite || owner.OwnerID == nil || *owner.OwnerID != ids[0] || owner.TripID == nil || *owner.TripID != trip || owner.Destination == nil || *owner.Destination != "private destination" {
		t.Fatal(owner)
	}
	if !member.Available || !member.CanViewItinerary || member.CanInvite || member.Destination == nil {
		t.Fatal(member)
	}
	for _, card := range []tripCardState{owner, member} {
		if len(card.Stages) != 1 || card.Stages[0].StartsAt == nil || *card.Stages[0].StartsAt != "07:45" || card.Stages[0].Name == nil || *card.Stages[0].Name != "private stage name" || !card.Stages[0].Done {
			t.Fatal("missing stage metadata", card)
		}
	}
	t.Run("live_itinerary_order_and_updates", func(t *testing.T) {
		const first = "00000000-0000-4000-8000-000000000098"
		const tied = "00000000-0000-4000-8000-000000000100"
		const untimed = "00000000-0000-4000-8000-000000000101"
		const nextPosition = "00000000-0000-4000-8000-000000000102"
		const nextDay = "00000000-0000-4000-8000-000000000103"
		exec(`INSERT INTO travel_trip_stages(user_id,trip_id,id,day,note,starts_at,name,done,position) VALUES
			($1,$2,$3,'2026-12-24','fixture','07:45','同じ時間',FALSE,0),
			($1,$2,$4,'2026-12-24','fixture',NULL,'Không giờ',FALSE,0),
			($1,$2,$5,'2026-12-24','fixture','06:30','Đến ga',FALSE,1),
			($1,$2,$6,'2026-12-25','fixture','06:00','Ngày sau',FALSE,0)`, ids[0], trip, tied, untimed, nextPosition, nextDay)
		verify := func(want []string) []tripCardStage {
			t.Helper()
			a, b := read(0), read(1)
			if !reflect.DeepEqual(a.Stages, b.Stages) || len(a.Stages) != len(want) {
				t.Fatal("card itinerary differs between participants")
			}
			for i, id := range want {
				if a.Stages[i].ID != id {
					t.Fatalf("stage %d got %s want %s", i, a.Stages[i].ID, id)
				}
			}
			return a.Stages
		}
		stages := verify([]string{first, tied, untimed, nextPosition, nextDay})
		if stages[1].Name == nil || *stages[1].Name != "同じ時間" || stages[2].StartsAt != nil || stages[3].StartsAt == nil || *stages[3].StartsAt != "06:30" {
			t.Fatal("wrong tied, untimed, or position metadata")
		}
		exec("UPDATE travel_trip_stages SET position=0,starts_at='05:30',done=TRUE,name='Đổi giờ' WHERE user_id=$1 AND trip_id=$2 AND id=$3", ids[0], trip, nextPosition)
		exec("UPDATE travel_trip_stages SET deleted_at=NOW() WHERE user_id=$1 AND trip_id=$2 AND id=$3", ids[0], trip, tied)
		stages = verify([]string{nextPosition, first, untimed, nextDay})
		if !stages[0].Done || stages[0].Name == nil || *stages[0].Name != "Đổi giờ" || stages[0].StartsAt == nil || *stages[0].StartsAt != "05:30" {
			t.Fatal("existing card did not reflect updated itinerary")
		}
		var stored []byte
		var count int
		if e := db.QueryRow(ctx, "SELECT payload FROM message_structured_data WHERE message_id=$1", msg.ID).Scan(&stored); e != nil || string(stored) != string(payload) {
			t.Fatal("reading updated itinerary changed the message payload", e)
		}
		if e := db.QueryRow(ctx, "SELECT count(*) FROM messages WHERE conversation_id=$1 AND kind='trip_card'", room).Scan(&count); e != nil || count != 2 {
			t.Fatal("reading updated itinerary created extra cards", count, e)
		}
	})
	for _, i := range []int{2, 3} {
		x := read(i)
		if !x.Available || x.CanInvite || x.CanViewItinerary || x.Title == nil || *x.Title != "Fixture trip" || x.StartDate == nil || *x.StartDate != "2026-12-24" || x.EndDate == nil || x.Destination != nil || x.OwnerID != nil || x.OwnerUsername != nil || x.TripID != nil || len(x.Stages) != 0 {
			t.Fatal("outsider got private trip data", x)
		}
	}
	call(4, "GET", path, "", 404)
	var count int
	if err = db.QueryRow(ctx, "SELECT count(*) FROM travel_trip_members WHERE user_id=$1 AND trip_id=$2::uuid", ids[0], trip).Scan(&count); err != nil || count != 2 {
		t.Fatal("card granted membership", count, err)
	}
	exec("UPDATE travel_trips SET shared=FALSE,title='Updated trip' WHERE user_id=$1 AND id=$2::uuid", ids[0], trip)
	if x := read(2); x.Available || x.Title != nil || x.StartDate != nil {
		t.Fatal("private trip still exposed", x)
	}
	if x := read(1); !x.Available || x.Title == nil || *x.Title != "Updated trip" {
		t.Fatal("accepted member lost rights", x)
	}
	exec("DELETE FROM travel_trip_members WHERE user_id=$1 AND trip_id=$2::uuid AND member_id=$3", ids[0], trip, ids[1])
	if x := read(1); x.Available || x.Destination != nil {
		t.Fatal("removed member can view", x)
	}
	call(1, "POST", base, input, 404)
	exec("UPDATE travel_trips SET shared=TRUE WHERE user_id=$1 AND id=$2::uuid", ids[0], trip)
	if x := read(1); !x.Available || x.CanViewItinerary || x.Destination != nil || len(x.Stages) != 0 {
		t.Fatal(x)
	}
	// A block with trip owner removes even the shared preview.
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[0], ids[2])
	call(2, "GET", path, "", 404)
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[0], ids[2])
	exec("DELETE FROM travel_trips WHERE user_id=$1 AND id=$2::uuid", ids[0], trip)
	for _, i := range []int{0, 1, 2, 3} {
		if x := read(i); x.Available || x.Title != nil || x.TripID != nil {
			t.Fatal("deleted trip exposed", x)
		}
	}
	if list := string(call(2, "GET", fmt.Sprintf("/api/conversations/%d/messages", room), "", 200)); !strings.Contains(list, "trip_card") || strings.Contains(list, "Updated trip") || strings.Contains(list, trip) || strings.Contains(list, "private stage name") {
		t.Fatal("history copied private trip", list)
	}
}
