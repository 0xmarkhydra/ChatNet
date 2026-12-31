package main

import (
	"context"
	"errors"
	"math/big"
	"net/http"
	"sort"
	"strconv"
	"strings"
	"time"

	traveldomain "chatnet/cmd/feed/internal/travel"
	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

type tripBalance struct {
	UserID      int64 `json:"userId"`
	AmountMinor int64 `json:"amountMinor"`
}
type tripTransfer struct {
	FromUserID  int64 `json:"fromUserId"`
	ToUserID    int64 `json:"toUserId"`
	AmountMinor int64 `json:"amountMinor"`
}
type currencyBalances struct {
	Currency  string         `json:"currency"`
	Balances  []tripBalance  `json:"balances"`
	Transfers []tripTransfer `json:"transfers"`
}

func netTripBalances(balances []tripBalance) ([]tripTransfer, bool) {
	total := new(big.Int)
	debtors, creditors := []tripBalance{}, []tripBalance{}
	for _, b := range balances {
		if b.AmountMinor < -traveldomain.MaxExpenseMinor || b.AmountMinor > traveldomain.MaxExpenseMinor {
			return nil, false
		}
		total.Add(total, big.NewInt(b.AmountMinor))
		if b.AmountMinor < 0 {
			b.AmountMinor = -b.AmountMinor
			debtors = append(debtors, b)
		} else if b.AmountMinor > 0 {
			creditors = append(creditors, b)
		}
	}
	if total.Sign() != 0 {
		return nil, false
	}
	// Largest amounts first; a user ID breaks ties deterministically.
	sortBalances := func(items []tripBalance) {
		sort.Slice(items, func(i, j int) bool {
			if items[i].AmountMinor == items[j].AmountMinor {
				return items[i].UserID < items[j].UserID
			}
			return items[i].AmountMinor > items[j].AmountMinor
		})
	}
	sortBalances(debtors)
	sortBalances(creditors)
	transfers := []tripTransfer{}
	for i, j := 0, 0; i < len(debtors) && j < len(creditors); {
		amount := min(debtors[i].AmountMinor, creditors[j].AmountMinor)
		transfers = append(transfers, tripTransfer{debtors[i].UserID, creditors[j].UserID, amount})
		debtors[i].AmountMinor -= amount
		creditors[j].AmountMinor -= amount
		if debtors[i].AmountMinor == 0 {
			i++
		}
		if creditors[j].AmountMinor == 0 {
			j++
		}
	}
	return transfers, true
}

func (s *server) mountTravelSettlements(mux *http.ServeMux) {
	wrap := func(h http.HandlerFunc) http.Handler {
		return authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h)
	}
	for _, base := range []string{"/api/feed/travel/shared/{username}/{id}", "/api/feed/travel/me/trips/{id}"} {
		mux.Handle("GET "+base+"/balances", wrap(s.listTripBalances))
		mux.Handle("GET "+base+"/settlements", wrap(s.listTravelSettlements))
		mux.Handle("POST "+base+"/settlements", wrap(s.createTravelSettlement))
		mux.Handle("POST "+base+"/settlements/{settlementId}/confirm", wrap(func(w http.ResponseWriter, r *http.Request) { s.changeTravelSettlement(w, r, "confirm") }))
		mux.Handle("POST "+base+"/settlements/{settlementId}/cancel", wrap(func(w http.ResponseWriter, r *http.Request) { s.changeTravelSettlement(w, r, "cancel") }))
	}
}

func (s *server) listTripBalances(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	owner, trip, err := expenseTripAccess(ctx, tx, r, claims.UserID)
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	rows, err := tx.Query(ctx, `WITH deltas AS (
 SELECT currency,paid_by AS participant,amount_minor AS delta FROM travel_expenses WHERE user_id=$1 AND trip_id=$2::uuid AND deleted_at IS NULL
 UNION ALL SELECT e.currency,p.participant_id,-p.amount_minor FROM travel_expense_shares p JOIN travel_expenses e ON e.user_id=p.user_id AND e.trip_id=p.trip_id AND e.id=p.expense_id WHERE e.user_id=$1 AND e.trip_id=$2::uuid AND e.deleted_at IS NULL
 UNION ALL SELECT currency,sender_id,amount_minor FROM travel_expense_settlements WHERE user_id=$1 AND trip_id=$2::uuid AND status='confirmed'
 UNION ALL SELECT currency,recipient_id,-amount_minor FROM travel_expense_settlements WHERE user_id=$1 AND trip_id=$2::uuid AND status='confirmed'
 ), currencies AS (SELECT DISTINCT currency FROM deltas UNION SELECT currency FROM travel_trip_budgets WHERE user_id=$1 AND trip_id=$2::uuid),
 members AS (SELECT $1::bigint AS participant UNION SELECT member_id FROM travel_trip_members WHERE user_id=$1 AND trip_id=$2::uuid AND accepted),
 all_deltas AS (SELECT * FROM deltas UNION ALL SELECT c.currency,m.participant,0::bigint FROM currencies c CROSS JOIN members m)
 SELECT currency,participant,SUM(delta)::text FROM all_deltas GROUP BY currency,participant ORDER BY currency,participant`, owner, trip)
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	defer rows.Close()
	result := []currencyBalances{}
	for rows.Next() {
		var currency, raw string
		var id int64
		if err = rows.Scan(&currency, &id, &raw); err != nil {
			expenseAccessError(w, err)
			return
		}
		v, err := strconv.ParseInt(raw, 10, 64)
		if err != nil || v < -traveldomain.MaxExpenseMinor || v > traveldomain.MaxExpenseMinor {
			httpx.Error(w, 409, "balance exceeds supported minor units")
			return
		}
		if len(result) == 0 || result[len(result)-1].Currency != currency {
			result = append(result, currencyBalances{Currency: currency, Balances: []tripBalance{}})
		}
		result[len(result)-1].Balances = append(result[len(result)-1].Balances, tripBalance{id, v})
	}
	if err = rows.Err(); err != nil {
		expenseAccessError(w, err)
		return
	}
	for i := range result {
		transfers, ok := netTripBalances(result[i].Balances)
		if !ok {
			httpx.Error(w, 503, "balance unavailable")
			return
		}
		result[i].Transfers = transfers
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, map[string]any{"currencies": result})
}

type travelSettlement struct {
	ID          string     `json:"id"`
	FromUserID  int64      `json:"fromUserId"`
	ToUserID    int64      `json:"toUserId"`
	AmountMinor int64      `json:"amountMinor"`
	Currency    string     `json:"currency"`
	Status      string     `json:"status"`
	CreatedAt   time.Time  `json:"createdAt"`
	ConfirmedAt *time.Time `json:"confirmedAt,omitempty"`
	CancelledAt *time.Time `json:"cancelledAt,omitempty"`
	CancelledBy *int64     `json:"cancelledBy,omitempty"`
}

const settlementSQL = `SELECT id::text,sender_id,recipient_id,amount_minor,currency,status,created_at,confirmed_at,cancelled_at,cancelled_by FROM travel_expense_settlements`

func scanSettlement(row interface{ Scan(...any) error }) (travelSettlement, error) {
	var x travelSettlement
	err := row.Scan(&x.ID, &x.FromUserID, &x.ToUserID, &x.AmountMinor, &x.Currency, &x.Status, &x.CreatedAt, &x.ConfirmedAt, &x.CancelledAt, &x.CancelledBy)
	return x, err
}
func readSettlement(ctx context.Context, tx pgx.Tx, owner int64, trip, id string, lock bool) (travelSettlement, error) {
	q := settlementSQL + " WHERE user_id=$1 AND trip_id=$2::uuid AND id=$3::uuid"
	if lock {
		q += " FOR UPDATE"
	}
	return scanSettlement(tx.QueryRow(ctx, q, owner, trip, id))
}

func (s *server) listTravelSettlements(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	limit, offset := 50, 0
	if raw := r.URL.Query().Get("limit"); raw != "" {
		n, err := strconv.Atoi(raw)
		if err != nil || n < 1 || n > 100 {
			httpx.Error(w, 400, "invalid limit")
			return
		}
		limit = n
	}
	if raw := r.URL.Query().Get("offset"); raw != "" {
		n, err := strconv.Atoi(raw)
		if err != nil || n < 0 || n > 1000000 {
			httpx.Error(w, 400, "invalid offset")
			return
		}
		offset = n
	}
	currency := strings.TrimSpace(r.URL.Query().Get("currency"))
	if currency != "" {
		var ok bool
		currency, ok = traveldomain.NormalizeExpenseCurrency(currency)
		if !ok {
			httpx.Error(w, 400, "invalid currency")
			return
		}
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	owner, trip, err := expenseTripAccess(ctx, tx, r, claims.UserID)
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	rows, err := tx.Query(ctx, settlementSQL+" WHERE user_id=$1 AND trip_id=$2::uuid AND ($5='' OR currency=$5) ORDER BY created_at DESC,id DESC LIMIT $3 OFFSET $4", owner, trip, limit+1, offset, currency)
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	defer rows.Close()
	items := []travelSettlement{}
	for rows.Next() {
		x, err := scanSettlement(rows)
		if err != nil {
			expenseAccessError(w, err)
			return
		}
		items = append(items, x)
	}
	if err = rows.Err(); err != nil {
		expenseAccessError(w, err)
		return
	}
	next := 0
	if len(items) > limit {
		items = items[:limit]
		next = offset + limit
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, map[string]any{"items": items, "nextOffset": next})
}

func (s *server) createTravelSettlement(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	owner, trip, err := expenseTripAccess(ctx, tx, r, claims.UserID)
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	var input struct {
		ID          string `json:"id"`
		ToUserID    int64  `json:"toUserId"`
		AmountMinor int64  `json:"amountMinor"`
		Currency    string `json:"currency"`
	}
	if !travelDecodeLimit(w, r, &input, 4096) {
		return
	}
	id, err := uuid.Parse(input.ID)
	currency, valid := traveldomain.NormalizeExpenseCurrency(input.Currency)
	if err != nil || id == uuid.Nil || !valid || input.ToUserID <= 0 || input.ToUserID == claims.UserID || input.AmountMinor <= 0 || input.AmountMinor > traveldomain.MaxExpenseMinor {
		httpx.Error(w, 400, "invalid settlement")
		return
	}
	same := func(x travelSettlement) bool {
		return x.FromUserID == claims.UserID && x.ToUserID == input.ToUserID && x.AmountMinor == input.AmountMinor && x.Currency == currency
	}
	existing, err := readSettlement(ctx, tx, owner, trip, id.String(), false)
	if err == nil {
		if !same(existing) {
			httpx.Error(w, 409, "settlement id already used")
			return
		}
		httpx.JSON(w, 200, existing)
		return
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		expenseAccessError(w, err)
		return
	}
	if input.ToUserID != owner {
		var member int64
		if err = tx.QueryRow(ctx, "SELECT m.member_id FROM travel_trip_members m WHERE m.user_id=$1 AND m.trip_id=$2::uuid AND m.member_id=$3 AND m.accepted AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$1 AND b.blocked_id=$3) OR (b.blocked_id=$1 AND b.blocker_id=$3)) FOR SHARE OF m", owner, trip, input.ToUserID).Scan(&member); err != nil {
			expenseAccessError(w, err)
			return
		}
	}
	var blocked bool
	if err = tx.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM user_blocks WHERE (blocker_id=$1 AND blocked_id=$2) OR (blocker_id=$2 AND blocked_id=$1))", claims.UserID, input.ToUserID).Scan(&blocked); err != nil {
		expenseAccessError(w, err)
		return
	}
	if blocked {
		httpx.Error(w, 404, "participant unavailable")
		return
	}
	tag, err := tx.Exec(ctx, `INSERT INTO travel_expense_settlements(user_id,trip_id,id,sender_id,recipient_id,currency,amount_minor)
 VALUES($1,$2::uuid,$3::uuid,$4,$5,$6,$7) ON CONFLICT DO NOTHING`, owner, trip, id.String(), claims.UserID, input.ToUserID, currency, input.AmountMinor)
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	x, err := readSettlement(ctx, tx, owner, trip, id.String(), false)
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	if !same(x) {
		httpx.Error(w, 409, "settlement id already used")
		return
	}
	status := 201
	if tag.RowsAffected() == 0 {
		status = 200
	}
	if err = tx.Commit(ctx); err != nil {
		expenseAccessError(w, err)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, status, x)
}

func (s *server) changeTravelSettlement(w http.ResponseWriter, r *http.Request, action string) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	owner, trip, err := expenseTripAccess(ctx, tx, r, claims.UserID)
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	id, err := uuid.Parse(r.PathValue("settlementId"))
	if err != nil {
		expenseAccessError(w, pgx.ErrNoRows)
		return
	}
	x, err := readSettlement(ctx, tx, owner, trip, id.String(), true)
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	if claims.UserID != x.FromUserID && claims.UserID != x.ToUserID {
		httpx.Error(w, 403, "settlement party required")
		return
	}
	if action == "confirm" {
		if claims.UserID != x.ToUserID {
			httpx.Error(w, 403, "recipient confirmation required")
			return
		}
		if x.Status == "cancelled" {
			httpx.Error(w, 409, "settlement cancelled")
			return
		}
		if x.Status == "sent" {
			_, err = tx.Exec(ctx, "UPDATE travel_expense_settlements SET status='confirmed',confirmed_at=NOW() WHERE user_id=$1 AND trip_id=$2::uuid AND id=$3::uuid", owner, trip, id.String())
		}
	} else if action == "cancel" {
		if x.Status != "cancelled" {
			_, err = tx.Exec(ctx, "UPDATE travel_expense_settlements SET status='cancelled',cancelled_at=NOW(),cancelled_by=$4 WHERE user_id=$1 AND trip_id=$2::uuid AND id=$3::uuid", owner, trip, id.String(), claims.UserID)
		}
	} else {
		httpx.Error(w, 400, "invalid action")
		return
	}
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	x, err = readSettlement(ctx, tx, owner, trip, id.String(), false)
	if err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "cannot update settlement")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, x)
}
