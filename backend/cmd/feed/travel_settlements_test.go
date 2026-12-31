package main

import (
	"context"
	"encoding/json"
	"fmt"
	"math/rand"
	"net/http"
	"net/http/httptest"
	"os"
	"reflect"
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

func TestNetTripBalancesRandom(t *testing.T) {
	rng := rand.New(rand.NewSource(42))
	for round := 0; round < 300; round++ {
		n := 2 + rng.Intn(15)
		balances := make([]traveldomain.TripBalance, n)
		for i := range balances {
			balances[i].UserID = int64(i + 1)
		}
		for i := 0; i < 60; i++ {
			a, b := rng.Intn(n), rng.Intn(n)
			amount := int64(rng.Intn(100000))
			balances[a].AmountMinor += amount
			balances[b].AmountMinor -= amount
		}
		first, ok := traveldomain.NetTripBalances(balances)
		if !ok {
			t.Fatalf("round %d invalid zero sum", round)
		}
		second, ok := traveldomain.NetTripBalances(balances)
		if !ok || !reflect.DeepEqual(first, second) {
			t.Fatalf("round %d nondeterministic", round)
		}
		result := map[int64]int64{}
		for _, b := range balances {
			result[b.UserID] = b.AmountMinor
		}
		for _, x := range first {
			if x.AmountMinor <= 0 || x.FromUserID == x.ToUserID {
				t.Fatalf("invalid transfer %+v", x)
			}
			result[x.FromUserID] += x.AmountMinor
			result[x.ToUserID] -= x.AmountMinor
		}
		for id, v := range result {
			if v != 0 {
				t.Fatalf("round %d user %d residual %d", round, id, v)
			}
		}
		if len(first) > n-1 {
			t.Fatalf("round %d excessive transfers %d", round, len(first))
		}
	}
	if _, ok := traveldomain.NetTripBalances([]traveldomain.TripBalance{{UserID: 1, AmountMinor: 1}, {UserID: 2, AmountMinor: 0}}); ok {
		t.Fatal("nonzero sum accepted")
	}
	if _, ok := traveldomain.NetTripBalances([]traveldomain.TripBalance{{UserID: 1, AmountMinor: -traveldomain.MaxExpenseMinor}, {UserID: 2, AmountMinor: traveldomain.MaxExpenseMinor}}); !ok {
		t.Fatal("exact max rejected")
	}
}

func TestTravelSettlementIntegration(t *testing.T) {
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
		names[i] = fmt.Sprintf("ts_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		session := uuid.NewString()
		if _, err = db.Exec(ctx, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+interval '1 hour',$3::uuid)", "settlement-fixture-"+session, ids[i], session); err != nil {
			t.Fatal(err)
		}
		tokens[i], err = authx.Sign("settlement-test", ids[i], names[i], names[i], session)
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
	exec("INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) VALUES($1,$2::uuid,$3,true),($1,$2::uuid,$4,true)", ids[0], trip, ids[1], ids[2])
	s := &server{db: db, redis: rdb, jwtSecret: "settlement-test"}
	mux := http.NewServeMux()
	s.mountTravelExpenses(mux)
	s.mountTravelSettlements(mux)
	base := fmt.Sprintf("/api/feed/travel/shared/%s/%s", names[0], trip)
	call := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s %s: %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	expense := uuid.NewString()
	expenseBody := func(amount, version int64) string {
		return fmt.Sprintf(`{"id":%q,"name":"JPY lunch","amountMinor":%d,"currency":"JPY","paidBy":%d,"day":"2026-12-25","splitMethod":"equal","participants":[{"userId":%d},{"userId":%d},{"userId":%d}],"version":%d}`, expense, amount, ids[0], ids[0], ids[1], ids[2], version)
	}
	call(0, "POST", base+"/expenses", expenseBody(100, 0), 201)
	call(0, "POST", base+"/expenses", fmt.Sprintf(`{"id":%q,"name":"USD fixture","amountMinor":10,"currency":"USD","paidBy":%d,"day":"2026-12-25","splitMethod":"amount","participants":[{"userId":%d,"amountMinor":10}]}`, uuid.NewString(), ids[0], ids[1]), 201)
	read := func(actor int) map[string]map[int64]int64 {
		t.Helper()
		var v struct{ Currencies []currencyBalances }
		if err := json.Unmarshal(call(actor, "GET", base+"/balances", "", 200), &v); err != nil {
			t.Fatal(err)
		}
		out := map[string]map[int64]int64{}
		for _, c := range v.Currencies {
			m := map[int64]int64{}
			var sum int64
			for _, b := range c.Balances {
				m[b.UserID] = b.AmountMinor
				sum += b.AmountMinor
			}
			if sum != 0 {
				t.Fatalf("currency %s nonzero sum %d", c.Currency, sum)
			}
			out[c.Currency] = m
		}
		return out
	}
	check := func(a, b, c int64) {
		t.Helper()
		v := read(0)
		if v["JPY"][ids[0]] != a || v["JPY"][ids[1]] != b || v["JPY"][ids[2]] != c || v["USD"][ids[0]] != 10 || v["USD"][ids[1]] != -10 {
			t.Fatalf("balances %+v", v)
		}
	}
	call(3, "GET", base+"/balances", "", 404)
	check(66, -33, -33)
	sid := uuid.NewString()
	body := fmt.Sprintf(`{"id":%q,"toUserId":%d,"amountMinor":33,"currency":"JPY"}`, sid, ids[0])
	path := base + "/settlements/" + sid
	call(1, "POST", base+"/settlements", body, 201)
	call(1, "POST", base+"/settlements", body, 200)
	call(1, "POST", base+"/settlements", strings.Replace(body, "\"amountMinor\":33", "\"amountMinor\":34", 1), 409)
	check(66, -33, -33)
	call(1, "POST", path+"/confirm", "", 403)
	call(2, "POST", path+"/confirm", "", 403)
	call(3, "POST", path+"/confirm", "", 404)
	call(0, "POST", path+"/confirm", "", 200)
	call(0, "POST", path+"/confirm", "", 200)
	check(33, 0, -33)
	call(0, "PUT", base+"/expenses/"+expense, expenseBody(200, 1), 200)
	check(100, -34, -66)
	var history struct{ Items []travelSettlement }
	if err = json.Unmarshal(call(2, "GET", base+"/settlements?currency=JPY", "", 200), &history); err != nil || len(history.Items) != 1 || history.Items[0].Status != "confirmed" || history.Items[0].ConfirmedAt == nil {
		t.Fatalf("history %+v %v", history, err)
	}
	call(2, "POST", path+"/cancel", "", 403)
	call(1, "POST", path+"/cancel", "", 200)
	call(1, "POST", path+"/cancel", "", 200)
	check(133, -67, -66)
	call(0, "POST", path+"/confirm", "", 409)
	if err = json.Unmarshal(call(0, "GET", base+"/settlements", "", 200), &history); err != nil || len(history.Items) != 1 || history.Items[0].Status != "cancelled" || history.Items[0].ConfirmedAt == nil || history.Items[0].CancelledBy == nil || *history.Items[0].CancelledBy != ids[1] {
		t.Fatalf("cancelled history %+v %v", history, err)
	}
	exec("DELETE FROM travel_trip_members WHERE user_id=$1 AND trip_id=$2::uuid AND member_id=$3", ids[0], trip, ids[2])
	check(133, -67, -66)
	call(2, "GET", base+"/balances", "", 404)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
}
