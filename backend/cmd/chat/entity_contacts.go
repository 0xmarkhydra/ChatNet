package main

import (
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"os"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
)

type entityContact struct {
	ID        int64  `json:"id"`
	Version   int64  `json:"version"`
	Nickname  string `json:"nickname"`
	Note      string `json:"note"`
	Favorite  bool   `json:"favorite"`
	UpdatedAt string `json:"updatedAt,omitempty"`
}

const contactRowsSQL = `
		WITH pairs AS (
		  SELECT user_high AS id,created_at,updated_at FROM friend_connections
		  WHERE user_low=$1 AND status='accepted' AND ($2::timestamptz IS NULL OR (created_at,user_high)<($2,$3))
		  UNION ALL
		  SELECT user_low AS id,created_at,updated_at FROM friend_connections
		  WHERE user_high=$1 AND status='accepted' AND ($2::timestamptz IS NULL OR (created_at,user_low)<($2,$3))
		)
		SELECT u.id,u.version,u.username,u.display_name,COALESCE(u.bio,''),COALESCE(u.city,''),
		       COALESCE(u.workplace,''),COALESCE(u.school,''),COALESCE(u.avatar_ref,'')<>'',COALESCE(u.cover_ref,'')<>'',
		       COALESCE(m.version,0)+1,COALESCE(m.nickname,''),COALESCE(m.note,''),COALESCE(m.favorite,FALSE),p.created_at,p.updated_at,u.show_online_status
		FROM pairs p JOIN users u ON u.id=p.id
		LEFT JOIN friend_contact_metadata m ON m.owner_id=$1 AND m.contact_id=u.id
		WHERE NOT EXISTS (SELECT 1 FROM user_blocks b WHERE
		  (b.blocker_id=$1 AND b.blocked_id=u.id) OR (b.blocker_id=u.id AND b.blocked_id=$1))
		  AND ($5::bigint[] IS NULL OR u.id=ANY($5))
		ORDER BY p.created_at DESC,p.id DESC LIMIT $4`

func (s *server) listEntityContacts(w http.ResponseWriter, r *http.Request) {
	if os.Getenv("CHATNET_CONTACTS_ENTITY_PILOT") != "1" {
		httpx.CodedError(w, r, http.StatusNotFound, "NOT_FOUND", "route not found")
		return
	}
	claims, _ := authx.ClaimsFromContext(r.Context())
	q := r.URL.Query()
	if q.Get("sync") == "1" {
		s.listLiveContacts(w, r, claims.UserID)
		return
	}
	limit := 25
	if raw := q.Get("limit"); raw != "" {
		var err error
		limit, err = strconv.Atoi(raw)
		if err != nil || limit < 1 || limit > 100 {
			httpx.CodedError(w, r, http.StatusBadRequest, "INVALID_REQUEST", "invalid limit")
			return
		}
	}
	now := time.Now().UTC()
	scope := fmt.Sprintf("contacts:%d", claims.UserID)
	issued := now.Truncate(time.Hour)
	var sortTime *time.Time
	var lastID int64
	if raw := q.Get("cursor"); raw != "" {
		cursor, err := httpx.ParseCursor(raw, scope, now)
		if err != nil {
			code := "INVALID_CURSOR"
			if errors.Is(err, httpx.ErrExpiredCursor) {
				code = "CURSOR_EXPIRED"
			}
			httpx.CodedError(w, r, http.StatusBadRequest, code, err.Error())
			return
		}
		sortTime, lastID, issued = &cursor.SortTime, cursor.ID, cursor.IssuedAt
	}
	rows, err := s.db.Query(r.Context(), contactRowsSQL, claims.UserID, sortTime, lastID, limit+1, nil)
	if err != nil {
		httpx.CodedError(w, r, http.StatusServiceUnavailable, "SERVICE_UNAVAILABLE", "cannot load contacts")
		return
	}
	defer rows.Close()
	ids := make([]int64, 0, limit)
	users := make(map[int64]entityUser)
	contacts := make(map[int64]entityContact)
	var lastTime time.Time
	hasMore := false
	for rows.Next() {
		if len(ids) == limit {
			hasMore = true
			break
		}
		var u entityUser
		var c entityContact
		var created, updated time.Time
		var showOnline bool
		if err := rows.Scan(&u.ID, &u.Version, &u.Username, &u.DisplayName, &u.Bio, &u.City, &u.Workplace, &u.School,
			&u.AvatarSet, &u.CoverSet, &c.Version, &c.Nickname, &c.Note, &c.Favorite, &created, &updated, &showOnline); err != nil {
			httpx.CodedError(w, r, http.StatusServiceUnavailable, "SERVICE_UNAVAILABLE", "cannot load contacts")
			return
		}
		c.ID = u.ID
		ids = append(ids, u.ID)
		users[u.ID], contacts[u.ID], lastTime = u, c, created
	}
	if rows.Err() != nil {
		httpx.CodedError(w, r, http.StatusServiceUnavailable, "SERVICE_UNAVAILABLE", "cannot load contacts")
		return
	}
	meta := map[string]any{"hasMore": hasMore}
	if hasMore {
		meta["nextCursor"] = (httpx.Cursor{Scope: scope, SortTime: lastTime.UTC(), ID: ids[len(ids)-1], IssuedAt: issued}).Encode()
	}
	envelope := map[string]any{"schema": "chatnet.entities.v1", "object": map[string]any{"user": users, "contact": contacts}, "meta": meta}
	if sortTime == nil {
		envelope["has"] = map[string][]int64{"contact:all": ids}
	} else {
		envelope["changes"] = map[string]any{"contact:all": map[string][]int64{"append": ids}}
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
