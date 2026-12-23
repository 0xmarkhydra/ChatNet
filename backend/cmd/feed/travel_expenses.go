package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"math/big"
	"net/http"
	"sort"
	"strconv"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

const maxExpenseMinor int64 = 9007199254740991

type expenseShareInput struct {
	UserID      int64  `json:"userId"`
	AmountMinor *int64 `json:"amountMinor,omitempty"`
	Parts       *int64 `json:"parts,omitempty"`
}
type travelExpenseInput struct {
	ID           string              `json:"id,omitempty"`
	Name         string              `json:"name"`
	AmountMinor  int64               `json:"amountMinor"`
	Currency     string              `json:"currency"`
	PaidBy       int64               `json:"paidBy"`
	Day          string              `json:"day"`
	SplitMethod  string              `json:"splitMethod"`
	Participants []expenseShareInput `json:"participants"`
	Version      int64               `json:"version,omitempty"`
}
type travelExpenseShare struct {
	UserID      int64  `json:"userId"`
	AmountMinor int64  `json:"amountMinor"`
	Parts       *int64 `json:"parts,omitempty"`
}
type travelExpense struct {
	ID           string               `json:"id"`
	CreatorID    int64                `json:"creatorId"`
	Name         string               `json:"name"`
	AmountMinor  int64                `json:"amountMinor"`
	Currency     string               `json:"currency"`
	PaidBy       int64                `json:"paidBy"`
	Day          string               `json:"day"`
	SplitMethod  string               `json:"splitMethod"`
	Version      int64                `json:"version"`
	Participants []travelExpenseShare `json:"participants"`
	createHash   string
	deleted      bool
}
type travelBudget struct {
	Currency    string `json:"currency"`
	AmountMinor int64  `json:"amountMinor"`
	Version     int64  `json:"version"`
}

func normalizeExpenseCurrency(raw string) (string, bool) {
	v := strings.ToUpper(strings.TrimSpace(raw))
	if len(v) != 3 {
		return "", false
	}
	for _, r := range v {
		if r < 'A' || r > 'Z' {
			return "", false
		}
	}
	return v, true
}

func normalizeExpense(input *travelExpenseInput) ([]travelExpenseShare, bool) {
	input.Name = strings.TrimSpace(input.Name)
	var currencyOK bool
	input.Currency, currencyOK = normalizeExpenseCurrency(input.Currency)
	day, err := time.Parse("2006-01-02", input.Day)
	if err != nil || day.Year() < 1900 || day.Year() > 2100 || !currencyOK || input.PaidBy <= 0 || input.AmountMinor <= 0 || input.AmountMinor > maxExpenseMinor ||
		!utf8.ValidString(input.Name) || utf8.RuneCountInString(input.Name) < 1 || utf8.RuneCountInString(input.Name) > 120 || strings.IndexFunc(input.Name, unicode.IsControl) >= 0 ||
		len(input.Participants) < 1 || len(input.Participants) > 51 {
		return nil, false
	}
	sort.Slice(input.Participants, func(i, j int) bool { return input.Participants[i].UserID < input.Participants[j].UserID })
	shares := make([]travelExpenseShare, len(input.Participants))
	var total int64
	for i, p := range input.Participants {
		if p.UserID <= 0 || i > 0 && p.UserID == input.Participants[i-1].UserID {
			return nil, false
		}
		shares[i].UserID = p.UserID
		switch input.SplitMethod {
		case "equal":
			if p.AmountMinor != nil || p.Parts != nil {
				return nil, false
			}
			total++
		case "amount":
			if p.AmountMinor == nil || p.Parts != nil || *p.AmountMinor < 0 || *p.AmountMinor > input.AmountMinor-total {
				return nil, false
			}
			shares[i].AmountMinor = *p.AmountMinor
			total += *p.AmountMinor
		case "parts":
			if p.Parts == nil || p.AmountMinor != nil || *p.Parts <= 0 || *p.Parts > maxExpenseMinor-total {
				return nil, false
			}
			total += *p.Parts
			shares[i].Parts = p.Parts
		default:
			return nil, false
		}
	}
	if input.SplitMethod == "amount" {
		return shares, total == input.AmountMinor
	}
	var assigned int64
	for i := range shares {
		weight := int64(1)
		if shares[i].Parts != nil {
			weight = *shares[i].Parts
		}
		value := new(big.Int).Mul(big.NewInt(input.AmountMinor), big.NewInt(weight))
		value.Quo(value, big.NewInt(total))
		shares[i].AmountMinor = value.Int64()
		assigned += shares[i].AmountMinor
	}
	for i := int64(0); i < input.AmountMinor-assigned; i++ {
		shares[i].AmountMinor++
	}
	return shares, true
}

func (s *server) mountTravelExpenses(mux *http.ServeMux) {
	wrap := func(h http.HandlerFunc) http.Handler {
		return authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h)
	}
	for _, base := range []string{"/api/feed/travel/shared/{username}/{id}", "/api/feed/travel/me/trips/{id}"} {
		mux.Handle("GET "+base+"/expenses", wrap(s.listTravelExpenses))
		mux.Handle("POST "+base+"/expenses", wrap(s.writeTravelExpense))
		for _, method := range []string{"GET", "PUT", "DELETE"} {
			mux.Handle(method+" "+base+"/expenses/{expenseId}", wrap(s.writeTravelExpense))
		}
		mux.Handle("PUT "+base+"/budgets/{currency}", wrap(s.writeTravelBudget))
	}
}

func expenseTripAccess(ctx context.Context, tx pgx.Tx, r *http.Request, viewer int64) (int64, string, error) {
	trip, err := uuid.Parse(r.PathValue("id"))
	if err != nil {
		return 0, "", pgx.ErrNoRows
	}
	username := strings.ToLower(strings.TrimSpace(r.PathValue("username")))
	var owner int64
	err = tx.QueryRow(ctx, `SELECT t.user_id FROM travel_trips t JOIN users u ON u.id=t.user_id
 WHERE t.id=$1::uuid AND (($3='' AND t.user_id=$2) OR ($3<>'' AND u.username=$3))
 AND `+travelNotBlocked+` FOR SHARE OF t`, trip.String(), viewer, username).Scan(&owner)
	if err != nil {
		return 0, "", err
	}
	if owner != viewer {
		var member int64
		if err = tx.QueryRow(ctx, "SELECT member_id FROM travel_trip_members WHERE user_id=$1 AND trip_id=$2::uuid AND member_id=$3 AND accepted FOR SHARE", owner, trip.String(), viewer).Scan(&member); err != nil {
			return 0, "", err
		}
	}
	return owner, trip.String(), nil
}

func expenseAccessError(w http.ResponseWriter, err error) {
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "trip or expense not found")
	} else {
		httpx.Error(w, 503, "expense unavailable")
	}
}

const expenseSelectSQL = `SELECT e.id::text,e.creator_id,e.name,e.amount_minor,e.currency,e.paid_by,e.day::text,e.split_method,e.version,e.create_hash,e.deleted_at IS NOT NULL,
 COALESCE((SELECT jsonb_agg(jsonb_build_object('userId',p.participant_id,'amountMinor',p.amount_minor,'parts',p.parts) ORDER BY p.participant_id)
 FROM travel_expense_shares p WHERE p.user_id=e.user_id AND p.trip_id=e.trip_id AND p.expense_id=e.id),'[]'::jsonb)
 FROM travel_expenses e`

func scanTravelExpense(row interface{ Scan(...any) error }) (travelExpense, error) {
	var e travelExpense
	var raw []byte
	err := row.Scan(&e.ID, &e.CreatorID, &e.Name, &e.AmountMinor, &e.Currency, &e.PaidBy, &e.Day, &e.SplitMethod, &e.Version, &e.createHash, &e.deleted, &raw)
	if err == nil {
		err = json.Unmarshal(raw, &e.Participants)
	}
	return e, err
}

func readTravelExpense(ctx context.Context, tx pgx.Tx, owner int64, trip, id string) (travelExpense, error) {
	return scanTravelExpense(tx.QueryRow(ctx, expenseSelectSQL+" WHERE e.user_id=$1 AND e.trip_id=$2::uuid AND e.id=$3::uuid", owner, trip, id))
}

func expenseParticipantsAllowed(ctx context.Context, tx pgx.Tx, owner int64, trip string, input travelExpenseInput, prior *travelExpense) (bool, error) {
	allowed := map[int64]bool{owner: true}
	if prior != nil {
		allowed[prior.PaidBy] = true
		for _, p := range prior.Participants {
			allowed[p.UserID] = true
		}
	}
	rows, err := tx.Query(ctx, `SELECT member_id FROM travel_trip_members m WHERE m.user_id=$1 AND m.trip_id=$2::uuid AND m.accepted
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$1 AND b.blocked_id=m.member_id) OR (b.blocked_id=$1 AND b.blocker_id=m.member_id)) FOR SHARE OF m`, owner, trip)
	if err != nil {
		return false, err
	}
	defer rows.Close()
	for rows.Next() {
		var id int64
		if err = rows.Scan(&id); err != nil {
			return false, err
		}
		allowed[id] = true
	}
	if err = rows.Err(); err != nil {
		return false, err
	}
	if !allowed[input.PaidBy] {
		return false, nil
	}
	for _, p := range input.Participants {
		if !allowed[p.UserID] {
			return false, nil
		}
	}
	return true, nil
}

func writeExpenseShares(ctx context.Context, tx pgx.Tx, owner int64, trip, id string, shares []travelExpenseShare) error {
	if _, err := tx.Exec(ctx, "DELETE FROM travel_expense_shares WHERE user_id=$1 AND trip_id=$2::uuid AND expense_id=$3::uuid", owner, trip, id); err != nil {
		return err
	}
	users, amounts, parts := make([]int64, len(shares)), make([]int64, len(shares)), make([]int64, len(shares))
	for i, p := range shares {
		users[i], amounts[i] = p.UserID, p.AmountMinor
		if p.Parts != nil {
			parts[i] = *p.Parts
		}
	}
	_, err := tx.Exec(ctx, `INSERT INTO travel_expense_shares(user_id,trip_id,expense_id,participant_id,amount_minor,parts)
 SELECT $1,$2::uuid,$3::uuid,v.user_id,v.amount_minor,NULLIF(v.parts,0) FROM unnest($4::bigint[],$5::bigint[],$6::bigint[]) v(user_id,amount_minor,parts)`, owner, trip, id, users, amounts, parts)
	return err
}

func (s *server) listTravelExpenses(w http.ResponseWriter, r *http.Request) {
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
	rows, err := tx.Query(ctx, expenseSelectSQL+" WHERE e.user_id=$1 AND e.trip_id=$2::uuid AND e.deleted_at IS NULL ORDER BY e.day DESC,e.id DESC LIMIT $3 OFFSET $4", owner, trip, limit+1, offset)
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	items := []travelExpense{}
	for rows.Next() {
		e, err := scanTravelExpense(rows)
		if err != nil {
			rows.Close()
			expenseAccessError(w, err)
			return
		}
		items = append(items, e)
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	next := 0
	if len(items) > limit {
		items = items[:limit]
		next = offset + limit
	}
	rows, err = tx.Query(ctx, "SELECT currency,amount_minor,version FROM travel_trip_budgets WHERE user_id=$1 AND trip_id=$2::uuid ORDER BY currency", owner, trip)
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	defer rows.Close()
	budgets := []travelBudget{}
	for rows.Next() {
		var b travelBudget
		if err = rows.Scan(&b.Currency, &b.AmountMinor, &b.Version); err != nil {
			expenseAccessError(w, err)
			return
		}
		budgets = append(budgets, b)
	}
	if err = rows.Err(); err != nil {
		expenseAccessError(w, err)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, map[string]any{"items": items, "budgets": budgets, "nextOffset": next})
}

func (s *server) writeTravelExpense(w http.ResponseWriter, r *http.Request) {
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
	var prior travelExpense
	var id string
	if r.Method != http.MethodPost {
		parsed, err := uuid.Parse(r.PathValue("expenseId"))
		if err != nil {
			expenseAccessError(w, pgx.ErrNoRows)
			return
		}
		id = parsed.String()
		prior, err = readTravelExpense(ctx, tx, owner, trip, id)
		if err != nil {
			expenseAccessError(w, err)
			return
		}
		if prior.deleted {
			expenseAccessError(w, pgx.ErrNoRows)
			return
		}
		if r.Method == http.MethodGet {
			w.Header().Set("Cache-Control", "no-store")
			httpx.JSON(w, 200, prior)
			return
		}
		if claims.UserID != owner && claims.UserID != prior.CreatorID {
			httpx.Error(w, 403, "expense editor required")
			return
		}
		if r.Method == http.MethodDelete {
			version, err := strconv.ParseInt(r.URL.Query().Get("version"), 10, 64)
			if err != nil || version < 1 {
				httpx.Error(w, 400, "invalid version")
				return
			}
			tag, err := tx.Exec(ctx, "UPDATE travel_expenses SET deleted_at=NOW(),version=version+1 WHERE user_id=$1 AND trip_id=$2::uuid AND id=$3::uuid AND version=$4 AND deleted_at IS NULL", owner, trip, id, version)
			if err != nil {
				expenseAccessError(w, err)
				return
			}
			if tag.RowsAffected() != 1 {
				httpx.Error(w, 409, "expense changed")
				return
			}
			if err = tx.Commit(ctx); err != nil {
				expenseAccessError(w, err)
				return
			}
			w.WriteHeader(204)
			return
		}
	}
	var input travelExpenseInput
	if !travelDecodeLimit(w, r, &input, 16384) {
		return
	}
	shares, valid := normalizeExpense(&input)
	if !valid {
		httpx.Error(w, 400, "invalid expense or split")
		return
	}
	var hash string
	if r.Method == http.MethodPost {
		parsed, err := uuid.Parse(input.ID)
		if err != nil || parsed == uuid.Nil || input.Version > 1 || input.Version < 0 {
			httpx.Error(w, 400, "invalid expense id or version")
			return
		}
		id = parsed.String()
		input.ID = id
		input.Version = 0
		raw, _ := json.Marshal(input)
		h := sha256.Sum256(raw)
		hash = hex.EncodeToString(h[:])
		existing, err := readTravelExpense(ctx, tx, owner, trip, id)
		if err == nil {
			if existing.CreatorID != claims.UserID || existing.createHash != hash || existing.deleted {
				httpx.Error(w, 409, "expense id already used")
				return
			}
			httpx.JSON(w, 200, existing)
			return
		}
		if !errors.Is(err, pgx.ErrNoRows) {
			expenseAccessError(w, err)
			return
		}
	} else if input.Version < 1 || input.Version != prior.Version {
		httpx.Error(w, 409, "expense changed")
		return
	} else if input.ID != "" && input.ID != id {
		httpx.Error(w, 400, "expense id mismatch")
		return
	}
	var previous *travelExpense
	if r.Method != http.MethodPost {
		previous = &prior
	}
	allowed, err := expenseParticipantsAllowed(ctx, tx, owner, trip, input, previous)
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	if !allowed {
		httpx.Error(w, 400, "participant not eligible")
		return
	}
	status := 200
	if r.Method == http.MethodPost {
		tag, err := tx.Exec(ctx, `INSERT INTO travel_expenses(user_id,trip_id,id,creator_id,paid_by,name,amount_minor,currency,day,split_method,create_hash)
 VALUES($1,$2::uuid,$3::uuid,$4,$5,$6,$7,$8,$9::date,$10,$11) ON CONFLICT DO NOTHING`, owner, trip, id, claims.UserID, input.PaidBy, input.Name, input.AmountMinor, input.Currency, input.Day, input.SplitMethod, hash)
		if err != nil {
			expenseAccessError(w, err)
			return
		}
		if tag.RowsAffected() == 0 {
			existing, err := readTravelExpense(ctx, tx, owner, trip, id)
			if err != nil {
				expenseAccessError(w, err)
				return
			}
			if existing.CreatorID != claims.UserID || existing.createHash != hash || existing.deleted {
				httpx.Error(w, 409, "expense id already used")
				return
			}
			httpx.JSON(w, 200, existing)
			return
		}
		status = 201
	} else {
		tag, err := tx.Exec(ctx, `UPDATE travel_expenses SET paid_by=$4,name=$5,amount_minor=$6,currency=$7,day=$8::date,split_method=$9,version=version+1
 WHERE user_id=$1 AND trip_id=$2::uuid AND id=$3::uuid AND version=$10 AND deleted_at IS NULL`, owner, trip, id, input.PaidBy, input.Name, input.AmountMinor, input.Currency, input.Day, input.SplitMethod, input.Version)
		if err != nil {
			expenseAccessError(w, err)
			return
		}
		if tag.RowsAffected() != 1 {
			httpx.Error(w, 409, "expense changed")
			return
		}
	}
	if err = writeExpenseShares(ctx, tx, owner, trip, id, shares); err != nil {
		expenseAccessError(w, err)
		return
	}
	out, err := readTravelExpense(ctx, tx, owner, trip, id)
	if err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "cannot save expense")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, status, out)
}

func (s *server) writeTravelBudget(w http.ResponseWriter, r *http.Request) {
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
	if owner != claims.UserID {
		httpx.Error(w, 403, "trip owner required")
		return
	}
	currency, valid := normalizeExpenseCurrency(r.PathValue("currency"))
	var input struct {
		Currency    string `json:"currency"`
		AmountMinor *int64 `json:"amountMinor"`
		Version     int64  `json:"version"`
	}
	if !travelDecodeLimit(w, r, &input, 2048) {
		return
	}
	if !valid || input.AmountMinor == nil || *input.AmountMinor < 0 || *input.AmountMinor > maxExpenseMinor || input.Version < 0 || (input.Currency != "" && input.Currency != currency) {
		httpx.Error(w, 400, "invalid budget")
		return
	}
	b := travelBudget{Currency: currency, AmountMinor: *input.AmountMinor, Version: input.Version}
	var tagErr error
	var updated bool
	if b.Version == 0 {
		tag, err := tx.Exec(ctx, "INSERT INTO travel_trip_budgets(user_id,trip_id,currency,amount_minor) VALUES($1,$2::uuid,$3,$4) ON CONFLICT DO NOTHING", owner, trip, currency, b.AmountMinor)
		tagErr = err
		updated = tag.RowsAffected() == 1
		b.Version = 1
	} else {
		tag, err := tx.Exec(ctx, "UPDATE travel_trip_budgets SET amount_minor=$4,version=version+1 WHERE user_id=$1 AND trip_id=$2::uuid AND currency=$3 AND version=$5", owner, trip, currency, b.AmountMinor, b.Version)
		tagErr = err
		updated = tag.RowsAffected() == 1
		b.Version++
	}
	if tagErr != nil {
		expenseAccessError(w, tagErr)
		return
	}
	if !updated {
		httpx.Error(w, 409, "budget changed")
		return
	}
	if err = tx.Commit(ctx); err != nil {
		expenseAccessError(w, err)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, b)
}
