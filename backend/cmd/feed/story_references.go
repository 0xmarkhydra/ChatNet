package main

import (
	"net/http"
	"strconv"
	"strings"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
)

const maxStoryReferenceIDs = 50

// Bound both the SQL work and the number of signed attachments per request.
func parseStoryReferenceIDs(raw string) ([]int64, bool) {
	count := strings.Count(raw, ",") + 1
	if count > maxStoryReferenceIDs {
		return nil, false
	}
	ids := make([]int64, 0, count)
	seen := make(map[int64]bool, count)
	for i := 0; i < count; i++ {
		part, rest, _ := strings.Cut(raw, ",")
		raw = rest
		id, err := strconv.ParseInt(part, 10, 64)
		if err != nil || id <= 0 || strconv.FormatInt(id, 10) != part {
			return nil, false
		}
		if !seen[id] {
			ids = append(ids, id)
			seen[id] = true
		}
	}
	return ids, true
}

// Resolve exact Story references without depending on the Feed's top-100 list.
// Missing, deleted, expired (including highlights) and blocked references all
// have the same representation: absent from the result. Never sign hidden media.
func (s *server) listStoryReferences(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok || claims == nil {
		httpx.Error(w, http.StatusUnauthorized, "unauthorized")
		return
	}
	ids, valid := parseStoryReferenceIDs(r.URL.Query().Get("ids"))
	if !valid {
		httpx.Error(w, http.StatusBadRequest, "invalid story references (1-50 ids)")
		return
	}
	rows, err := s.db.Query(r.Context(), `
		SELECT s.id,u.username,u.display_name,COALESCE(s.storage_ref,''),COALESCE(s.original_name,''),
		       COALESCE(s.content_type,''),COALESCE(s.size_bytes,0),s.kind,
		       COALESCE(s.text_content,''),COALESCE(s.text_background,''),s.created_at,s.expires_at,s.music
		FROM stories s JOIN users u ON u.id=s.user_id
		WHERE s.id=ANY($1::bigint[]) AND s.expires_at>NOW() AND `+storyViewerAllowedSQL+`
		ORDER BY s.id`, ids, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load story references")
		return
	}
	defer rows.Close()
	items := []story{}
	for rows.Next() {
		var item story
		var attachment mediax.Attachment
		if err := rows.Scan(&item.ID, &item.Author, &item.AuthorDisplayName,
			&attachment.StorageRef, &attachment.Name, &attachment.ContentType, &attachment.SizeBytes,
			&attachment.Kind, &item.Text, &item.Background, &item.CreatedAt, &item.ExpiresAt, &item.Music); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot load story references")
			return
		}
		if attachment.Kind != "text" {
			s.signStoryMedia(&attachment, item.ID, claims.UserID)
			item.Attachment = &attachment
		}
		items = append(items, item)
	}
	if rows.Err() != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load story references")
		return
	}
	httpx.JSON(w, http.StatusOK, items)
}
