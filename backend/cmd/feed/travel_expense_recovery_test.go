package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestTravelExpenseCommitRecoveryIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	cfg, err := disposableFeedReactionDBConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	t.Cleanup(func() {
		if err := rdb.Close(); err != nil {
			t.Error(err)
		}
	})
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	exec := func(t *testing.T, sql string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	cleanupSQL := func(t *testing.T, sql string, args ...any) {
		t.Helper()
		t.Cleanup(func() {
			cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if _, err := db.Exec(cleanup, sql, args...); err != nil {
				t.Error(err)
			}
		})
	}
	var users [3]int64
	var names, tokens [3]string
	stamp := time.Now().UnixNano()
	for i := range users {
		names[i] = fmt.Sprintf("expense_recovery_%d_%d", stamp, i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		cleanupSQL(t, "DELETE FROM users WHERE id=$1", users[i])
		session := uuid.NewString()
		exec(t, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+interval '1 hour',$3::uuid)", "expense-recovery-fixture-"+session, users[i], session)
		tokens[i], err = authx.Sign("expense-recovery-fixture", users[i], names[i], names[i], session)
		if err != nil {
			t.Fatal(err)
		}
		active := fmt.Sprintf("chatnet:auth:session:active:%d:%s", users[i], session)
		revoked := fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", users[i], session)
		if n, err := rdb.Exists(ctx, active, revoked).Result(); err != nil || n != 0 {
			t.Fatal("fixture session cache already occupied", err)
		}
		t.Cleanup(func() {
			cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if err := rdb.Del(cleanup, active, revoked).Err(); err != nil {
				t.Error(err)
			}
		})
	}
	trip, expense, otherExpense, sid := uuid.NewString(), uuid.NewString(), uuid.NewString(), uuid.NewString()
	exec(t, "INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2::uuid,'recovery fixture','fixture destination','2026-12-25','2026-12-30')", users[0], trip)
	cleanupSQL(t, "DELETE FROM travel_trips WHERE user_id=$1 AND id=$2::uuid", users[0], trip)
	exec(t, "INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) VALUES($1,$2::uuid,$3,true)", users[0], trip, users[1])
	s := &server{db: db, redis: rdb, jwtSecret: "expense-recovery-fixture"}
	mux := http.NewServeMux()
	s.mountTravelExpenses(mux)
	s.mountTravelSettlements(mux)
	base := fmt.Sprintf("/api/feed/travel/shared/%s/%s", names[0], trip)
	item := base + "/expenses/" + expense
	call := func(t *testing.T, actor int, method, path, body string, want int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("actor=%d method=%s path=%s HTTP%d want%d", actor, method, path, w.Code, want)
		}
		return w.Body.Bytes()
	}
	jpy := func(name string, amount, version int64) string {
		// Deliberately reverse participant order to verify deterministic odd-unit rounding.
		return fmt.Sprintf(`{"id":%q,"name":%q,"amountMinor":%d,"currency":"JPY","paidBy":%d,"day":"2026-12-25","splitMethod":"equal","participants":[{"userId":%d},{"userId":%d}],"version":%d}`, expense, name, amount, users[0], users[1], users[0], version)
	}
	initialBody := jpy("Lunch", 101, 0)
	updatedBody := jpy("Lunch adjusted", 201, 1)
	call(t, 0, http.MethodPost, base+"/expenses", initialBody, http.StatusCreated)
	call(t, 0, http.MethodPost, base+"/expenses", fmt.Sprintf(`{"id":%q,"name":"USD fixture","amountMinor":10,"currency":"USD","paidBy":%d,"day":"2026-12-25","splitMethod":"amount","participants":[{"userId":%d,"amountMinor":10}]}`, otherExpense, users[0], users[1]), http.StatusCreated)
	settlement := fmt.Sprintf(`{"id":%q,"toUserId":%d,"amountMinor":20,"currency":"JPY"}`, sid, users[0])
	call(t, 1, http.MethodPost, base+"/settlements", settlement, http.StatusCreated)
	call(t, 0, http.MethodPost, base+"/settlements/"+sid+"/confirm", "", http.StatusOK)
	settled := call(t, 0, http.MethodGet, base+"/settlements?currency=JPY", "", http.StatusOK)
	var history struct{ Items []travelSettlement }
	if err = json.Unmarshal(settled, &history); err != nil || len(history.Items) != 1 ||
		history.Items[0].ID != sid || history.Items[0].Status != "confirmed" || history.Items[0].ConfirmedAt == nil || history.Items[0].AmountMinor != 20 {
		t.Fatal("fixture settlement not confirmed", err)
	}
	checkExpense := func(t *testing.T, name string, amount, version int64) []byte {
		t.Helper()
		raw := call(t, 0, http.MethodGet, item, "", http.StatusOK)
		var e travelExpense
		if err := json.Unmarshal(raw, &e); err != nil || e.ID != expense || e.Version != version || e.Name != name || e.AmountMinor != amount ||
			e.PaidBy != users[0] || e.CreatorID != users[0] || e.Currency != "JPY" || e.SplitMethod != "equal" ||
			len(e.Participants) != 2 || e.Participants[0].UserID != users[0] || e.Participants[0].AmountMinor != (amount+1)/2 ||
			e.Participants[1].UserID != users[1] || e.Participants[1].AmountMinor != amount/2 {
			t.Fatal("expense content, version or shares changed incorrectly", err)
		}
		var count int
		var sum int64
		if err := db.QueryRow(ctx, "SELECT count(*),COALESCE(sum(amount_minor),0) FROM travel_expense_shares WHERE user_id=$1 AND trip_id=$2::uuid AND expense_id=$3::uuid", users[0], trip, expense).Scan(&count, &sum); err != nil || count != 2 || sum != amount {
			t.Fatal("durable share count/sum mismatch", count, sum, err)
		}
		return raw
	}
	checkBalances := func(t *testing.T, wantJPY int64) []byte {
		t.Helper()
		raw := call(t, 1, http.MethodGet, base+"/balances", "", http.StatusOK)
		var view struct{ Currencies []currencyBalances }
		if err := json.Unmarshal(raw, &view); err != nil || len(view.Currencies) != 2 {
			t.Fatal("balance currency set mismatch", err)
		}
		want := map[string]int64{"JPY": wantJPY, "USD": 10}
		for _, c := range view.Currencies {
			expected, ok := want[c.Currency]
			if !ok || len(c.Balances) != 2 || len(c.Transfers) != 1 {
				t.Fatal("balance participants or transfers mismatch", c.Currency)
			}
			delete(want, c.Currency)
			bal := map[int64]int64{}
			for _, b := range c.Balances {
				bal[b.UserID] = b.AmountMinor
			}
			tr := c.Transfers[0]
			if bal[users[0]] != expected || bal[users[1]] != -expected ||
				tr.FromUserID != users[1] || tr.ToUserID != users[0] || tr.AmountMinor != expected {
				t.Fatal("ledger or suggested transfer mismatch", c.Currency)
			}
		}
		if len(want) != 0 {
			t.Fatal("required currency missing")
		}
		return raw
	}
	beforeExpense := checkExpense(t, "Lunch", 101, 1)
	beforeBalances := checkBalances(t, 30)
	t.Run("deferred commit failure", func(t *testing.T) {
		ident := pgx.Identifier{fmt.Sprintf("expense_recovery_%d", stamp)}.Sanitize()
		exec(t, "CREATE FUNCTION "+ident+"() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture expense commit fault'; END $$")
		cleanupSQL(t, "DROP FUNCTION "+ident+"()")
		exec(t, fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER UPDATE ON travel_expenses DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.user_id=%d AND NEW.trip_id='%s'::uuid AND NEW.id='%s'::uuid) EXECUTE FUNCTION %s()", ident, users[0], trip, expense, ident))
		cleanupSQL(t, "DROP TRIGGER "+ident+" ON travel_expenses")
		failed := call(t, 0, http.MethodPut, item, updatedBody, http.StatusServiceUnavailable)
		if !bytes.Contains(failed, []byte("cannot save expense")) {
			t.Fatal("unexpected failure path")
		}
		if !bytes.Equal(checkExpense(t, "Lunch", 101, 1), beforeExpense) ||
			!bytes.Equal(checkBalances(t, 30), beforeBalances) ||
			!bytes.Equal(call(t, 0, http.MethodGet, base+"/settlements?currency=JPY", "", http.StatusOK), settled) {
			t.Fatal("rollback changed the authoritative ledger or settlement history")
		}
	})
	if t.Failed() {
		return
	}
	call(t, 0, http.MethodPut, item, updatedBody, http.StatusOK)
	afterExpense := checkExpense(t, "Lunch adjusted", 201, 2)
	afterBalances := checkBalances(t, 80)
	call(t, 0, http.MethodPut, item, updatedBody, http.StatusConflict)
	if !bytes.Equal(checkExpense(t, "Lunch adjusted", 201, 2), afterExpense) ||
		!bytes.Equal(checkBalances(t, 80), afterBalances) ||
		!bytes.Equal(call(t, 0, http.MethodGet, base+"/settlements?currency=JPY", "", http.StatusOK), settled) {
		t.Fatal("stale retry altered ledger or confirmed settlement")
	}
	call(t, 2, http.MethodGet, item, "", http.StatusNotFound)
	call(t, 2, http.MethodGet, base+"/balances", "", http.StatusNotFound)
	t.Log("deferred commit fault preserved JPY30/-30 and USD10/-10; retry JPY80/-80, confirmed settlement history unchanged")
	t.Run("stable expense pagination and budgets", func(t *testing.T) {
		call(t, 0, http.MethodPut, base+"/budgets/USD", `{"amountMinor":500,"version":0}`, http.StatusOK)
		call(t, 0, http.MethodPut, base+"/budgets/JPY", `{"amountMinor":2000,"version":0}`, http.StatusOK)
		first, second := expense, otherExpense
		if first < second {
			first, second = second, first
		}
		expected := []travelBudget{{Currency: "JPY", AmountMinor: 2000, Version: 1}, {Currency: "USD", AmountMinor: 500, Version: 1}}
		for _, tc := range []struct {
			query string
			ids   []string
			next  int
		}{
			{"", []string{first, second}, 0},
			{"?limit=1", []string{first}, 1},
			{"?limit=1&offset=1", []string{second}, 0},
			{"?limit=2", []string{first, second}, 0},
			{"?limit=100&offset=2", nil, 0},
			{"?limit=100&offset=1000000", nil, 0},
		} {
			var page struct {
				Items      []travelExpense
				Budgets    []travelBudget
				NextOffset int
			}
			if err := json.Unmarshal(call(t, 1, http.MethodGet, base+"/expenses"+tc.query, "", http.StatusOK), &page); err != nil {
				t.Fatal(err)
			}
			if page.Items == nil || len(page.Items) != len(tc.ids) || page.NextOffset != tc.next || len(page.Budgets) != len(expected) {
				t.Fatalf("pagination %q: got %d items, next=%d, %d budgets", tc.query, len(page.Items), page.NextOffset, len(page.Budgets))
			}
			for i, id := range tc.ids {
				item := page.Items[i]
				if item.ID != id {
					t.Fatalf("pagination %q: unstable item order", tc.query)
				}
				if id == expense && (item.AmountMinor != 201 || item.Currency != "JPY" || item.Version != 2) ||
					id == otherExpense && (item.AmountMinor != 10 || item.Currency != "USD" || item.Version != 1) {
					t.Fatalf("pagination %q: stale amount, currency or version", tc.query)
				}
			}
			for i, budget := range page.Budgets {
				if budget != expected[i] {
					t.Fatalf("pagination %q: budget %d differs", tc.query, i)
				}
			}
		}
		for _, query := range []string{"?limit=0", "?limit=101", "?limit=abc", "?offset=-1", "?offset=1000001", "?offset=abc"} {
			call(t, 1, http.MethodGet, base+"/expenses"+query, "", http.StatusBadRequest)
		}
		if !bytes.Equal(checkExpense(t, "Lunch adjusted", 201, 2), afterExpense) ||
			!bytes.Equal(checkBalances(t, 80), afterBalances) {
			t.Fatal("pagination changed the ledger")
		}
	})
}
