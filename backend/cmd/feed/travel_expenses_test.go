package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	traveldomain "chatnet/cmd/feed/internal/travel"
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestNormalizeExpenseMinorUnits(t *testing.T) {
	val := func(v int64) *int64 { return &v }
	input := traveldomain.ExpenseInput{Name: "fixture", Currency: "jpy", PaidBy: 1, Day: "2026-12-25", AmountMinor: 100, SplitMethod: "equal", Participants: []traveldomain.ExpenseShareInput{{UserID: 3}, {UserID: 1}, {UserID: 2}}}
	shares, ok := traveldomain.NormalizeExpense(&input)
	if !ok || input.Currency != "JPY" || shares[0].UserID != 1 || shares[0].AmountMinor != 34 || shares[1].AmountMinor != 33 || shares[2].AmountMinor != 33 {
		t.Fatalf("equal %+v %v", shares, ok)
	}
	input.SplitMethod = "parts"
	input.Participants = []traveldomain.ExpenseShareInput{{UserID: 2, Parts: val(2)}, {UserID: 1, Parts: val(1)}}
	shares, ok = traveldomain.NormalizeExpense(&input)
	if !ok || shares[0].AmountMinor != 34 || shares[1].AmountMinor != 66 {
		t.Fatalf("parts %+v %v", shares, ok)
	}
	input.AmountMinor = traveldomain.MaxExpenseMinor
	input.Participants = []traveldomain.ExpenseShareInput{{UserID: 1, Parts: val(traveldomain.MaxExpenseMinor - 1)}, {UserID: 2, Parts: val(1)}}
	shares, ok = traveldomain.NormalizeExpense(&input)
	if !ok || shares[0].AmountMinor+shares[1].AmountMinor != traveldomain.MaxExpenseMinor {
		t.Fatalf("overflow-safe %+v %v", shares, ok)
	}
	input.AmountMinor = 100
	input.SplitMethod = "amount"
	input.Participants = []traveldomain.ExpenseShareInput{{UserID: 1, AmountMinor: val(40)}, {UserID: 2, AmountMinor: val(59)}}
	if _, ok = traveldomain.NormalizeExpense(&input); ok {
		t.Fatal("unequal sum accepted")
	}
	input.Participants[1].AmountMinor = val(60)
	shares, ok = traveldomain.NormalizeExpense(&input)
	if !ok || shares[0].AmountMinor != 40 || shares[1].AmountMinor != 60 {
		t.Fatalf("exact amounts %+v %v", shares, ok)
	}
}

func TestTravelExpensesIntegration(t *testing.T) {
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
	var ids [4]int64
	var names, tokens [4]string
	for i := range ids {
		names[i] = fmt.Sprintf("te_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		session := uuid.NewString()
		if _, err = db.Exec(ctx, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+interval '1 hour',$3::uuid)", "expense-fixture-"+session, ids[i], session); err != nil {
			t.Fatal(err)
		}
		tokens[i], err = authx.Sign("expense-test", ids[i], names[i], names[i], session)
		if err != nil {
			t.Fatal(err)
		}
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	trip := uuid.NewString()
	exec("INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2::uuid,'fixture trip','fixture destination','2026-12-25','2026-12-30')", ids[0], trip)
	exec("INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) VALUES($1,$2::uuid,$3,true),($1,$2::uuid,$4,true),($1,$2::uuid,$5,false)", ids[0], trip, ids[1], ids[2], ids[3])
	s := &server{db: db, redis: rdb, jwtSecret: "expense-test"}
	mux := http.NewServeMux()
	s.mountTravelExpenses(mux)
	base := fmt.Sprintf("/api/feed/travel/shared/%s/%s", names[0], trip)
	me := fmt.Sprintf("/api/feed/travel/me/trips/%s", trip)
	request := func(actor int, method, path, body string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	call := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		w := request(actor, method, path, body)
		if w.Code != status {
			t.Fatalf("%s %s: %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	id := uuid.NewString()
	body := func(expenseID, name string, amount int64, version int64) string {
		return fmt.Sprintf(`{"id":%q,"name":%q,"amountMinor":%d,"currency":"JPY","paidBy":%d,"day":"2026-12-25","splitMethod":"equal","participants":[{"userId":%d},{"userId":%d},{"userId":%d}],"version":%d}`, expenseID, name, amount, ids[0], ids[2], ids[0], ids[1], version)
	}
	post := body(id, "Lunch", 100, 0)
	call(3, "GET", base+"/expenses", "", 404)
	call(3, "POST", base+"/expenses", post, 404)
	call(1, "POST", base+"/expenses", strings.Replace(post, "\"amountMinor\":100", "\"amountMinor\":100.5", 1), 400)
	var e travelExpense
	if err = json.Unmarshal(call(1, "POST", base+"/expenses", post, 201), &e); err != nil || e.ID != id || e.Version != 1 || e.CreatorID != ids[1] || e.PaidBy != ids[0] || e.Participants[0].AmountMinor != 34 || e.Participants[1].AmountMinor != 33 || e.Participants[2].AmountMinor != 33 {
		t.Fatalf("created %+v %v", e, err)
	}
	call(1, "POST", base+"/expenses", post, 200)
	call(1, "POST", base+"/expenses", body(id, "changed", 100, 0), 409)
	path := base + "/expenses/" + id
	call(2, "PUT", path, body(id, "not editor", 100, 1), 403)
	call(3, "GET", path, "", 404)
	call(0, "PUT", me+"/budgets/JPY", `{"amountMinor":1000,"version":0}`, 200)
	call(1, "PUT", base+"/budgets/JPY", `{"amountMinor":1200,"version":1}`, 403)
	call(0, "PUT", me+"/budgets/JPY", `{"amountMinor":1200,"version":0}`, 409)
	var view struct {
		Items      []travelExpense
		Budgets    []travelBudget
		NextOffset int
	}
	if err = json.Unmarshal(call(1, "GET", base+"/expenses", "", 200), &view); err != nil || len(view.Items) != 1 || len(view.Budgets) != 1 || view.Budgets[0].AmountMinor != 1000 || view.Budgets[0].Currency != "JPY" {
		t.Fatalf("view %+v %v", view, err)
	}
	start := make(chan struct{})
	results := make(chan int, 2)
	for _, actor := range []int{0, 1} {
		go func(actor int) {
			<-start
			results <- request(actor, "PUT", path, body(id, fmt.Sprintf("edit %d", actor), 100, 1)).Code
		}(actor)
	}
	close(start)
	wins, conflicts := 0, 0
	for range 2 {
		switch code := <-results; code {
		case 200:
			wins++
		case 409:
			conflicts++
		default:
			t.Fatalf("edit race %d", code)
		}
	}
	if wins != 1 || conflicts != 1 {
		t.Fatalf("edit race %d %d", wins, conflicts)
	}
	if err = json.Unmarshal(call(0, "GET", me+"/expenses/"+id, "", 200), &e); err != nil || e.Version != 2 {
		t.Fatalf("version %+v %v", e, err)
	}
	exec("DELETE FROM travel_trip_members WHERE user_id=$1 AND trip_id=$2::uuid AND member_id=$3", ids[0], trip, ids[2])
	call(2, "GET", base+"/expenses", "", 404)
	if err = json.Unmarshal(call(0, "PUT", path, body(id, "historic", 101, 2), 200), &e); err != nil || e.Version != 3 || len(e.Participants) != 3 || e.Participants[2].UserID != ids[2] || e.Participants[0].AmountMinor != 34 || e.Participants[1].AmountMinor != 34 || e.Participants[2].AmountMinor != 33 {
		t.Fatalf("historic participants %+v %v", e, err)
	}
	call(0, "POST", me+"/expenses", body(uuid.NewString(), "new with leaver", 100, 0), 400)
	call(0, "DELETE", me+"/expenses/"+id+"?version=2", "", 409)
	call(0, "DELETE", me+"/expenses/"+id+"?version=3", "", 204)
	call(0, "GET", me+"/expenses/"+id, "", 404)
	call(1, "POST", base+"/expenses", post, 409)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
}
