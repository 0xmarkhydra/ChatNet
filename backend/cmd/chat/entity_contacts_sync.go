package main

import (
	"context"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

const contactHistoryLimit = 10000

var errContactResync = errors.New("contacts revision expired")

func contactHead(ctx context.Context, tx pgx.Tx, owner int64) (int64, error) {
	var revision int64
	err := tx.QueryRow(ctx, `SELECT revision FROM contact_sync_heads WHERE owner_id=$1`, owner).Scan(&revision)
	if errors.Is(err, pgx.ErrNoRows) {
		return 0, nil
	}
	return revision, err
}

type contactPage struct {
	ids          []int64
	users        map[int64]entityUser
	contacts     map[int64]entityContact
	lastTime     time.Time
	previousTime time.Time
	showOnline   map[int64]bool
}

// recordSortTime retains the last two row timestamps, the only ones needed
// to select the cursor after the optional lookahead row is removed.
func (page *contactPage) recordSortTime(created time.Time) {
	page.previousTime, page.lastTime = page.lastTime, created
}

// trimLookahead removes the single extra row fetched with limit+1.
// The caller supplies a validated positive limit and at most one lookahead row.
func (page *contactPage) trimLookahead(limit int) bool {
	if len(page.ids) <= limit {
		return false
	}
	extra := page.ids[limit]
	delete(page.users, extra)
	delete(page.contacts, extra)
	delete(page.showOnline, extra)
	page.ids = page.ids[:limit]
	page.lastTime = page.previousTime
	return true
}

func loadContactPage(ctx context.Context, tx pgx.Tx, owner, revision int64, before *time.Time, lastID int64, limit int, filter []int64) (contactPage, error) {
	page := contactPage{ids: []int64{}, users: map[int64]entityUser{}, contacts: map[int64]entityContact{}, showOnline: map[int64]bool{}}
	rows, err := tx.Query(ctx, contactRowsSQL, owner, before, lastID, limit, filter)
	if err != nil {
		return page, err
	}
	defer rows.Close()
	for rows.Next() {
		var u entityUser
		var c entityContact
		var created, updated time.Time
		var showOnline bool
		if err := rows.Scan(&u.ID, &u.Version, &u.Username, &u.DisplayName, &u.Bio, &u.City, &u.Workplace, &u.School,
			&u.AvatarSet, &u.CoverSet, &c.Version, &c.Nickname, &c.Note, &c.Favorite, &created, &updated, &showOnline); err != nil {
			return page, err
		}
		c.ID, c.Version = u.ID, revision+1
		c.UpdatedAt = updated.UTC().Format(time.RFC3339Nano)
		page.ids = append(page.ids, u.ID)
		page.recordSortTime(created)
		page.users[u.ID], page.contacts[u.ID] = u, c
		page.showOnline[u.ID] = showOnline
	}
	return page, rows.Err()
}

type contactPresenceState struct {
	ExpiresAt    string `json:"expiresAt"`
	OfflineSince int64  `json:"offlineSince"`
	Online       bool   `json:"online"`
}

// contactPresenceStates only encodes rows that have already been filtered
// and projected for the requesting viewer.
func contactPresenceStates(friends []friendConnection, expires string) map[string]contactPresenceState {
	state := make(map[string]contactPresenceState, len(friends))
	for _, friend := range friends {
		state["presence:"+strconv.FormatInt(friend.ID, 10)] = contactPresenceState{
			ExpiresAt: expires, OfflineSince: friend.OfflineSince, Online: friend.Online,
		}
	}
	return state
}

func (s *server) contactEnvelope(ctx context.Context, page contactPage, revision int64, more bool) map[string]any {
	envelope := map[string]any{
		"schema": "chatnet.entities.v1",
		"object": map[string]any{"user": page.users, "contact": page.contacts},
		"meta":   map[string]any{"hasMore": more, "revisions": map[string]int64{"contact:all": revision}, "syncCursor": strconv.FormatInt(revision, 10)},
	}
	if s.redis != nil && len(page.ids) > 0 {
		friends := make([]friendConnection, len(page.ids))
		eligible := make([]int, 0, len(page.ids))
		for i, id := range page.ids {
			friends[i].ID = id
			if page.showOnline[id] {
				eligible = append(eligible, i)
			}
		}
		s.fillListedFriendPresence(ctx, friends, eligible)
		expires := time.Now().UTC().Truncate(time.Minute).Add(time.Minute).Format(time.RFC3339)
		envelope["state"] = contactPresenceStates(friends, expires)
	}
	return envelope
}

// A delta contains current authorized objects, never historical private data.
func (s *server) contactDelta(ctx context.Context, tx pgx.Tx, owner, since, revision int64) (map[string]any, error) {
	if since < 0 || since > revision || revision-since > contactHistoryLimit {
		return nil, errContactResync
	}
	rows, err := tx.Query(ctx, `SELECT contact_id, bool_or(membership) FROM contact_sync_changes
		WHERE owner_id=$1 AND revision>$2 AND revision<=$3 GROUP BY contact_id ORDER BY contact_id`, owner, since, revision)
	if err != nil {
		return nil, err
	}
	ids := []int64{}
	membership := false
	for rows.Next() {
		var id int64
		var changed bool
		if err = rows.Scan(&id, &changed); err != nil {
			rows.Close()
			return nil, err
		}
		ids = append(ids, id)
		membership = membership || changed
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		return nil, err
	}
	page, err := loadContactPage(ctx, tx, owner, revision, nil, 0, contactHistoryLimit+1, ids)
	if err != nil {
		return nil, err
	}
	envelope := s.contactEnvelope(ctx, page, revision, false)
	envelope["changes"] = map[string]any{"contact:all": map[string]any{"append": []int64{}}}
	removed := []map[string]int64{}
	for _, id := range ids {
		if _, ok := page.contacts[id]; !ok {
			removed = append(removed, map[string]int64{"id": id, "version": revision + 1})
		}
	}
	if len(removed) > 0 {
		envelope["removed"] = map[string]any{"contact": removed}
	}
	if membership {
		// Relationship changes can insert in the middle of the ordered list.
		// Return IDs only, while keeping unchanged objects in the client store.
		rows, err := tx.Query(ctx, `SELECT id FROM (`+contactRowsSQL+`) contacts ORDER BY created_at DESC,id DESC`, owner, nil, int64(0), contactHistoryLimit+1, nil)
		if err != nil {
			return nil, err
		}
		order := []int64{}
		for rows.Next() {
			var id int64
			if err = rows.Scan(&id); err != nil {
				rows.Close()
				return nil, err
			}
			order = append(order, id)
		}
		err = rows.Err()
		rows.Close()
		if err != nil {
			return nil, err
		}
		if len(order) > contactHistoryLimit {
			return nil, errContactResync
		}
		delete(envelope, "changes")
		envelope["has"] = map[string][]int64{"contact:all": order}
	}
	return envelope, nil
}

func (s *server) listLiveContacts(w http.ResponseWriter, r *http.Request, owner int64) {
	q := r.URL.Query()
	limit := 100
	if raw := q.Get("limit"); raw != "" {
		var err error
		limit, err = strconv.Atoi(raw)
		if err != nil || limit < 1 || limit > 100 {
			httpx.CodedError(w, r, http.StatusBadRequest, "INVALID_REQUEST", "invalid limit")
			return
		}
	}
	tx, err := s.db.BeginTx(r.Context(), pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly})
	if err != nil {
		httpx.CodedError(w, r, http.StatusServiceUnavailable, "SERVICE_UNAVAILABLE", "cannot load contacts")
		return
	}
	defer tx.Rollback(r.Context())
	revision, err := contactHead(r.Context(), tx, owner)
	if err != nil {
		httpx.CodedError(w, r, http.StatusServiceUnavailable, "SERVICE_UNAVAILABLE", "cannot load contacts")
		return
	}
	var envelope map[string]any
	if q.Has("since") {
		since, parseErr := strconv.ParseInt(q.Get("since"), 10, 64)
		if parseErr != nil || since < 0 || q.Has("cursor") {
			httpx.CodedError(w, r, http.StatusBadRequest, "INVALID_REQUEST", "invalid revision")
			return
		}
		envelope, err = s.contactDelta(r.Context(), tx, owner, since, revision)
	} else {
		now := time.Now().UTC()
		scope := fmt.Sprintf("live-contacts:%d:%d", owner, revision)
		issued := now.Truncate(time.Hour)
		var before *time.Time
		var lastID int64
		if raw := q.Get("cursor"); raw != "" {
			cursor, parseErr := httpx.ParseCursor(raw, scope, now)
			if parseErr != nil {
				httpx.CodedError(w, r, http.StatusBadRequest, "CURSOR_EXPIRED", "restart contacts snapshot")
				return
			}
			before, lastID, issued = &cursor.SortTime, cursor.ID, cursor.IssuedAt
		}
		page, loadErr := loadContactPage(r.Context(), tx, owner, revision, before, lastID, limit+1, nil)
		err = loadErr
		if err == nil {
			more := page.trimLookahead(limit)
			envelope = s.contactEnvelope(r.Context(), page, revision, more)
			meta := envelope["meta"].(map[string]any)
			if more {
				meta["nextCursor"] = (httpx.Cursor{Scope: scope, SortTime: page.lastTime.UTC(), ID: page.ids[len(page.ids)-1], IssuedAt: issued}).Encode()
			}
			if before == nil {
				envelope["has"] = map[string][]int64{"contact:all": page.ids}
			} else {
				envelope["changes"] = map[string]any{"contact:all": map[string]any{"append": page.ids}}
			}
		}
	}
	if errors.Is(err, errContactResync) {
		httpx.CodedError(w, r, http.StatusBadRequest, "CURSOR_EXPIRED", "restart contacts snapshot")
		return
	}
	if err != nil {
		httpx.CodedError(w, r, http.StatusServiceUnavailable, "SERVICE_UNAVAILABLE", "cannot load contacts")
		return
	}
	body, err := json.Marshal(envelope)
	if err != nil {
		httpx.CodedError(w, r, http.StatusInternalServerError, "SERVICE_UNAVAILABLE", "cannot encode contacts")
		return
	}
	etag := fmt.Sprintf(`"%x"`, sha256.Sum256(body))
	w.Header().Set("Cache-Control", "private, no-cache")
	w.Header().Set("Vary", "Authorization")
	w.Header().Set("ETag", etag)
	for _, candidate := range strings.Split(r.Header.Get("If-None-Match"), ",") {
		candidate = strings.TrimSpace(candidate)
		if candidate == "*" || strings.TrimPrefix(candidate, "W/") == etag {
			w.WriteHeader(http.StatusNotModified)
			return
		}
	}
	w.Header().Set("Content-Type", "application/json")
	_, _ = w.Write(body)
}

func (s *server) renderContactChange(ctx context.Context, owner, revision int64) (string, bool) {
	tx, err := s.db.BeginTx(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly})
	if err != nil {
		return fmt.Sprintf(`{"type":"contacts.resync","revision":%d}`, revision), true
	}
	defer tx.Rollback(ctx)
	head, err := contactHead(ctx, tx, owner)
	if err != nil {
		return fmt.Sprintf(`{"type":"contacts.resync","revision":%d}`, revision), true
	}
	if head != revision || revision < 1 {
		return fmt.Sprintf(`{"type":"contacts.resync","revision":%d}`, head), true
	}
	envelope, err := s.contactDelta(ctx, tx, owner, revision-1, head)
	if err != nil {
		return fmt.Sprintf(`{"type":"contacts.resync","revision":%d}`, head), true
	}
	data, err := json.Marshal(map[string]any{"type": "contacts.changed", "revision": head, "entities": envelope})
	return string(data), err == nil
}
