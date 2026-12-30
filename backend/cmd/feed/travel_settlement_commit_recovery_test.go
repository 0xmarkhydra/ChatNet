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

func TestTravelSettlementCommitRecoveryIntegration(t *testing.T) {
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
		names[i] = fmt.Sprintf("settlement_recovery_%d_%d", stamp, i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		cleanupSQL(t, "DELETE FROM users WHERE id=$1", users[i])
		session := uuid.NewString()
		exec(t, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+interval '1 hour',$3::uuid)", "settlement-recovery-fixture-"+session, users[i], session)
		tokens[i], err = authx.Sign("settlement-recovery-fixture", users[i], names[i], names[i], session)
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
	s := &server{db: db, redis: rdb, jwtSecret: "settlement-recovery-fixture"}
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
	// The two currency ledgers must never affect each other.
	call(t, 0, http.MethodPost, base+"/expenses", fmt.Sprintf(`{"id":%q,"name":"JPY lunch","amountMinor":101,"currency":"JPY","paidBy":%d,"day":"2026-12-25","splitMethod":"equal","participants":[{"userId":%d},{"userId":%d}]}`, expense, users[0], users[1], users[0]), 201)
	call(t, 0, http.MethodPost, base+"/expenses", fmt.Sprintf(`{"id":%q,"name":"USD fixture","amountMinor":10,"currency":"USD","paidBy":%d,"day":"2026-12-25","splitMethod":"amount","participants":[{"userId":%d,"amountMinor":10}]}`, otherExpense, users[0], users[1]), 201)
	beforeExpense := call(t, 0, http.MethodGet, item, "", 200)
	beforeUSD := call(t, 0, http.MethodGet, base+"/expenses/"+otherExpense, "", 200)
	path := base + "/settlements/" + sid
	payload := fmt.Sprintf(`{"id":%q,"toUserId":%d,"amountMinor":20,"currency":"JPY"}`, sid, users[0])
	type snapshot struct {
		balances, history []byte
		row               travelSettlement
	}
	check := func(t *testing.T, state string, debt int64) snapshot {
		t.Helper()
		if !bytes.Equal(call(t, 0, http.MethodGet, item, "", 200), beforeExpense) || !bytes.Equal(call(t, 0, http.MethodGet, base+"/expenses/"+otherExpense, "", 200), beforeUSD) {
			t.Fatal("settlement modified original expenses")
		}
		var out snapshot
		out.balances = call(t, 1, http.MethodGet, base+"/balances", "", 200)
		var balance struct{ Currencies []currencyBalances }
		if json.Unmarshal(out.balances, &balance) != nil || len(balance.Currencies) != 2 {
			t.Fatal("invalid currency balances")
		}
		expected := map[string]int64{"JPY": debt, "USD": 10}
		for _, c := range balance.Currencies {
			want, ok := expected[c.Currency]
			if !ok || len(c.Balances) != 2 || len(c.Transfers) != 1 {
				t.Fatal("incorrect currency or transfer count")
			}
			delete(expected, c.Currency)
			values := map[int64]int64{}
			for _, v := range c.Balances {
				values[v.UserID] = v.AmountMinor
			}
			tr := c.Transfers[0]
			if values[users[0]] != want || values[users[1]] != -want || tr.FromUserID != users[1] || tr.ToUserID != users[0] || tr.AmountMinor != want {
				t.Fatalf("wrong ledger or transfer for %s", c.Currency)
			}
		}
		out.history = call(t, 0, http.MethodGet, base+"/settlements", "", 200)
		var history struct{ Items []travelSettlement }
		if json.Unmarshal(out.history, &history) != nil {
			t.Fatal("invalid settlement history")
		}
		var count int
		if err := db.QueryRow(ctx, "SELECT count(*) FROM travel_expense_settlements WHERE user_id=$1 AND trip_id=$2::uuid", users[0], trip).Scan(&count); err != nil {
			t.Fatal(err)
		}
		if state == "" {
			if count != 0 || len(history.Items) != 0 {
				t.Fatal("uncommitted settlement persisted")
			}
			return out
		}
		if count != 1 || len(history.Items) != 1 {
			t.Fatalf("settlement count=%d API count=%d", count, len(history.Items))
		}
		out.row = history.Items[0]
		x := out.row
		if x.ID != sid || x.FromUserID != users[1] || x.ToUserID != users[0] || x.AmountMinor != 20 || x.Currency != "JPY" || x.Status != state || x.CreatedAt.IsZero() {
			t.Fatal("settlement identity or amount changed")
		}
		switch state {
		case "sent":
			if x.ConfirmedAt != nil || x.CancelledAt != nil || x.CancelledBy != nil {
				t.Fatal("uncommitted lifecycle timestamp")
			}
		case "confirmed":
			if x.ConfirmedAt == nil || x.ConfirmedAt.Before(x.CreatedAt) || x.CancelledAt != nil || x.CancelledBy != nil {
				t.Fatal("invalid confirmation timestamp")
			}
		case "cancelled":
			if x.ConfirmedAt == nil || x.CancelledAt == nil || x.CancelledAt.Before(*x.ConfirmedAt) || x.CancelledBy == nil || *x.CancelledBy != users[1] {
				t.Fatal("invalid cancellation metadata")
			}
		}
		dbRow, e := scanSettlement(db.QueryRow(ctx, settlementSQL+" WHERE user_id=$1 AND trip_id=$2::uuid AND id=$3::uuid", users[0], trip, sid))
		apiJSON, e1 := json.Marshal(x)
		dbJSON, e2 := json.Marshal(dbRow)
		if e != nil || e1 != nil || e2 != nil || !bytes.Equal(apiJSON, dbJSON) {
			t.Fatal("API and durable settlement differ", e)
		}
		return out
	}
	same := func(t *testing.T, a, b snapshot) {
		t.Helper()
		if !bytes.Equal(a.balances, b.balances) || !bytes.Equal(a.history, b.history) {
			t.Fatal("settlement operation changed ledger or history unexpectedly")
		}
	}
	fault := func(t *testing.T, operation, state string) {
		t.Helper()
		ident := pgx.Identifier{fmt.Sprintf("settlement_recovery_%d_%s", stamp, state)}.Sanitize()
		exec(t, "CREATE FUNCTION "+ident+"() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture settlement commit fault'; END $$")
		cleanupSQL(t, "DROP FUNCTION "+ident+"()")
		exec(t, fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON travel_expense_settlements DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.user_id=%d AND NEW.trip_id='%s'::uuid AND NEW.id='%s'::uuid AND NEW.status='%s') EXECUTE FUNCTION %s()", ident, operation, users[0], trip, sid, state, ident))
		cleanupSQL(t, "DROP TRIGGER "+ident+" ON travel_expense_settlements")
	}
	open := check(t, "", 50)
	t.Run("create commit failure", func(t *testing.T) {
		fault(t, "INSERT", "sent")
		call(t, 1, http.MethodPost, base+"/settlements", payload, 503)
		same(t, open, check(t, "", 50))
	})
	if t.Failed() {
		return
	}
	call(t, 1, http.MethodPost, base+"/settlements", payload, 201)
	sent := check(t, "sent", 50)
	if !bytes.Equal(open.balances, sent.balances) {
		t.Fatal("unconfirmed settlement changed debt")
	}
	call(t, 1, http.MethodPost, base+"/settlements", payload, 200)
	same(t, sent, check(t, "sent", 50))
	call(t, 1, http.MethodPost, path+"/confirm", "", 403)
	call(t, 2, http.MethodPost, path+"/confirm", "", 404)
	t.Run("confirm commit failure", func(t *testing.T) {
		fault(t, "UPDATE", "confirmed")
		call(t, 0, http.MethodPost, path+"/confirm", "", 503)
		same(t, sent, check(t, "sent", 50))
	})
	if t.Failed() {
		return
	}
	call(t, 0, http.MethodPost, path+"/confirm", "", 200)
	confirmed := check(t, "confirmed", 30)
	if !confirmed.row.CreatedAt.Equal(sent.row.CreatedAt) {
		t.Fatal("confirmation replaced creation timestamp")
	}
	call(t, 0, http.MethodPost, path+"/confirm", "", 200)
	same(t, confirmed, check(t, "confirmed", 30))
	t.Run("cancel commit failure", func(t *testing.T) {
		fault(t, "UPDATE", "cancelled")
		call(t, 1, http.MethodPost, path+"/cancel", "", 503)
		same(t, confirmed, check(t, "confirmed", 30))
	})
	if t.Failed() {
		return
	}
	call(t, 1, http.MethodPost, path+"/cancel", "", 200)
	cancelled := check(t, "cancelled", 50)
	if !bytes.Equal(open.balances, cancelled.balances) || !cancelled.row.CreatedAt.Equal(sent.row.CreatedAt) || !cancelled.row.ConfirmedAt.Equal(*confirmed.row.ConfirmedAt) {
		t.Fatal("cancellation did not restore exact original debt and preserve history")
	}
	call(t, 1, http.MethodPost, path+"/cancel", "", 200)
	call(t, 0, http.MethodPost, path+"/confirm", "", 409)
	call(t, 2, http.MethodGet, base+"/settlements", "", 404)
	same(t, cancelled, check(t, "cancelled", 50))
	t.Run("currency filters and stable history pages", func(t *testing.T) {
		jpyID, usdID := uuid.NewString(), uuid.NewString()
		for _, pending := range []struct {
			id, currency string
			amount       int64
		}{{jpyID, "JPY", 7}, {usdID, "USD", 3}} {
			body := fmt.Sprintf(`{"id":%q,"toUserId":%d,"amountMinor":%d,"currency":%q}`, pending.id, users[0], pending.amount, pending.currency)
			call(t, 1, http.MethodPost, base+"/settlements", body, 201)
		}
		// Give the new records a shared timestamp to exercise the ID tie-breaker.
		exec(t, "UPDATE travel_expense_settlements SET created_at=$4 WHERE user_id=$1 AND trip_id=$2::uuid AND id=ANY($3::uuid[])", users[0], trip, []string{jpyID, usdID}, cancelled.row.CreatedAt.Add(time.Second))
		first, second := jpyID, usdID
		if first < second {
			first, second = second, first
		}
		want := map[string]struct {
			currency, status string
			amount           int64
		}{
			sid: {"JPY", "cancelled", 20}, jpyID: {"JPY", "sent", 7}, usdID: {"USD", "sent", 3},
		}
		for _, tc := range []struct {
			query string
			ids   []string
			next  int
		}{
			{"", []string{first, second, sid}, 0},
			{"?limit=1", []string{first}, 1},
			{"?limit=1&offset=1", []string{second}, 2},
			{"?limit=1&offset=2", []string{sid}, 0},
			{"?limit=2", []string{first, second}, 2},
			{"?limit=100&offset=3", nil, 0},
			{"?currency=jpy", []string{jpyID, sid}, 0},
			{"?currency=JPY&limit=1", []string{jpyID}, 1},
			{"?currency=JPY&limit=1&offset=1", []string{sid}, 0},
			{"?currency=USD", []string{usdID}, 0},
			{"?currency=EUR", nil, 0},
		} {
			var page struct {
				Items      []travelSettlement
				NextOffset int
			}
			if err := json.Unmarshal(call(t, 1, http.MethodGet, base+"/settlements"+tc.query, "", 200), &page); err != nil {
				t.Fatal(err)
			}
			if page.Items == nil || len(page.Items) != len(tc.ids) || page.NextOffset != tc.next {
				t.Fatalf("history %q: count=%d, next=%d", tc.query, len(page.Items), page.NextOffset)
			}
			for i, id := range tc.ids {
				item, expected := page.Items[i], want[id]
				if item.ID != id || item.Currency != expected.currency || item.Status != expected.status || item.AmountMinor != expected.amount ||
					item.FromUserID != users[1] || item.ToUserID != users[0] {
					t.Fatalf("history %q: order, lifecycle or amount changed", tc.query)
				}
				if id == sid && (item.CancelledAt == nil || !item.CancelledAt.Equal(*cancelled.row.CancelledAt) ||
					item.ConfirmedAt == nil || !item.ConfirmedAt.Equal(*cancelled.row.ConfirmedAt)) {
					t.Fatal("history lost cancellation or confirmation timestamp")
				}
			}
		}
		for _, query := range []string{"?limit=0", "?limit=101", "?offset=-1", "?offset=1000001", "?currency=US"} {
			call(t, 1, http.MethodGet, base+"/settlements"+query, "", 400)
		}
		if !bytes.Equal(call(t, 1, http.MethodGet, base+"/balances", "", 200), cancelled.balances) ||
			!bytes.Equal(call(t, 0, http.MethodGet, item, "", 200), beforeExpense) ||
			!bytes.Equal(call(t, 0, http.MethodGet, base+"/expenses/"+otherExpense, "", 200), beforeUSD) {
			t.Fatal("pending settlement or history reads changed the ledger")
		}
	})
}
