package main

import (
	"net/http"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
)

const maxEntityUserBatch = 100

type entityUser struct {
	ID          int64  `json:"id"`
	Version     int64  `json:"version"`
	Username    string `json:"username"`
	DisplayName string `json:"displayName"`
	Bio         string `json:"bio"`
	City        string `json:"city"`
	Workplace   string `json:"workplace"`
	School      string `json:"school"`
	AvatarSet   bool   `json:"avatarSet"`
	CoverSet    bool   `json:"coverSet"`
}

func (s *server) batchEntityUsers(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	claims, _ := authx.ClaimsFromContext(r.Context())
	var body struct {
		IDs []int64 `json:"ids"`
	}
	if !httpx.DecodeStrictJSON(http.MaxBytesReader(w, r.Body, 8192), &body) || len(body.IDs) == 0 || len(body.IDs) > maxEntityUserBatch {
		httpx.CodedError(w, r, http.StatusBadRequest, "INVALID_REQUEST", "invalid user ids")
		return
	}
	for _, id := range body.IDs {
		if id < 1 || id > 1<<53-1 {
			httpx.CodedError(w, r, http.StatusBadRequest, "INVALID_REQUEST", "invalid user ids")
			return
		}
	}
	// Match the visitor profile's block policy. ANY also removes duplicate IDs.
	rows, err := s.db.Query(r.Context(), `
		SELECT u.id,u.version,u.username,u.display_name,COALESCE(u.bio,''),COALESCE(u.city,''),
		       COALESCE(u.workplace,''),COALESCE(u.school,''),COALESCE(u.avatar_ref,'')<>'',COALESCE(u.cover_ref,'')<>''
		FROM users u WHERE u.id=ANY($1::bigint[])
		AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE
		    (b.blocker_id=$2 AND b.blocked_id=u.id) OR (b.blocker_id=u.id AND b.blocked_id=$2))`, body.IDs, claims.UserID)
	if err != nil {
		httpx.CodedError(w, r, http.StatusServiceUnavailable, "SERVICE_UNAVAILABLE", "cannot load users")
		return
	}
	defer rows.Close()
	users := make(map[int64]entityUser)
	for rows.Next() {
		var u entityUser
		if err := rows.Scan(&u.ID, &u.Version, &u.Username, &u.DisplayName, &u.Bio, &u.City, &u.Workplace, &u.School, &u.AvatarSet, &u.CoverSet); err != nil {
			httpx.CodedError(w, r, http.StatusServiceUnavailable, "SERVICE_UNAVAILABLE", "cannot load users")
			return
		}
		users[u.ID] = u
	}
	if rows.Err() != nil {
		httpx.CodedError(w, r, http.StatusServiceUnavailable, "SERVICE_UNAVAILABLE", "cannot load users")
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"schema": "chatnet.entities.v1", "object": map[string]any{"user": users}})
}
