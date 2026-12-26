package main

import (
	"context"
	"fmt"
	"net/http"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

const collectionAccessSQL = `(c.user_id=$2 OR
 (c.visibility_scope IS NULL AND c.shared) OR
 (c.visibility_scope='friends' AND EXISTS(SELECT 1 FROM friend_connections f
  WHERE f.user_low=LEAST(c.user_id,$2) AND f.user_high=GREATEST(c.user_id,$2) AND f.status='accepted')) OR
 (c.visibility_scope='group' AND EXISTS(SELECT 1 FROM conversations g
  JOIN conversation_members owner ON owner.conversation_id=g.id AND owner.user_id=c.user_id
  JOIN conversation_members viewer ON viewer.conversation_id=g.id AND viewer.user_id=$2
  WHERE g.id=c.shared_group_id AND g.type='group')))
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=c.user_id) OR (b.blocker_id=c.user_id AND b.blocked_id=$2))`
const collectionSelect = `SELECT c.id::text,c.title,c.shared,COALESCE(c.visibility_scope,CASE WHEN c.shared THEN 'public' ELSE 'private' END),
 c.shared_group_id,c.user_id,u.username,(SELECT count(*) FROM travel_collection_items i WHERE i.user_id=c.user_id AND i.collection_id=c.id AND i.place_id IS NOT NULL)
 FROM travel_collections c JOIN users u ON u.id=c.user_id`

func scanTravelCollection(row interface{ Scan(...any) error }) (travelCollection, error) {
	var v travelCollection
	err := row.Scan(&v.ID, &v.Title, &v.Shared, &v.Visibility, &v.GroupID, &v.OwnerID, &v.OwnerUsername, &v.PlaceCount)
	return v, err
}
func (s *server) myTravelCollections(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	c, _ := authx.ClaimsFromContext(r.Context())
	if !s.allowFeedWrite(w, r, "travel-collections", 60, time.Minute) {
		return
	}
	var after *string
	var afterOwner int64
	if raw := r.URL.Query().Get("after"); raw != "" {
		a, b, ok := strings.Cut(raw, ":")
		id, e := uuid.Parse(a)
		parsedOwner, e2 := strconv.ParseInt(b, 10, 64)
		// Assign the outer value explicitly; the cursor includes the owner to
		// avoid dropping colliding client-generated UUIDs across collections.
		if !ok || e != nil || e2 != nil || id == uuid.Nil || parsedOwner <= 0 {
			httpx.Error(w, 400, "invalid collection cursor")
			return
		}
		value := id.String()
		after = &value
		afterOwner = parsedOwner
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	// The sources are disjoint; each can contribute at most 51 rows to the page.
	rows, err := s.db.Query(ctx, `WITH blocked AS MATERIALIZED (
 SELECT blocked_id AS id FROM user_blocks WHERE blocker_id=$2
 UNION SELECT blocker_id FROM user_blocks WHERE blocked_id=$2
 ), friends AS (
 SELECT user_high AS id FROM friend_connections WHERE user_low=$2 AND status='accepted'
 UNION ALL SELECT user_low FROM friend_connections WHERE user_high=$2 AND status='accepted'
 ), page AS MATERIALIZED (
 (SELECT c.user_id,c.id FROM travel_collections c WHERE c.user_id=$2
 AND c.id>=COALESCE($1::uuid,'00000000-0000-0000-0000-000000000000'::uuid)
 AND ($1::uuid IS NULL OR (c.id,c.user_id)>($1::uuid,$3::bigint))
 AND c.user_id NOT IN (SELECT id FROM blocked) ORDER BY c.id,c.user_id LIMIT 51)
 UNION ALL
 SELECT c.user_id,c.id FROM friends f
 CROSS JOIN LATERAL (SELECT c.user_id,c.id FROM travel_collections c
 WHERE c.user_id=f.id AND c.visibility_scope='friends'
 AND c.id>=COALESCE($1::uuid,'00000000-0000-0000-0000-000000000000'::uuid)
 AND ($1::uuid IS NULL OR (c.id,c.user_id)>($1::uuid,$3::bigint))
 ORDER BY c.id,c.user_id LIMIT 51) c
 WHERE f.id NOT IN (SELECT id FROM blocked)
 UNION ALL
 SELECT c.user_id,c.id FROM conversation_members v JOIN conversations g ON g.id=v.conversation_id AND g.type='group'
 CROSS JOIN LATERAL (SELECT c.user_id,c.id FROM travel_collections c
 WHERE c.shared_group_id=g.id AND c.visibility_scope='group' AND c.user_id<>$2
 AND c.user_id NOT IN (SELECT id FROM blocked)
 AND EXISTS(SELECT 1 FROM conversation_members o WHERE o.conversation_id=g.id AND o.user_id=c.user_id)
 AND c.id>=COALESCE($1::uuid,'00000000-0000-0000-0000-000000000000'::uuid)
 AND ($1::uuid IS NULL OR (c.id,c.user_id)>($1::uuid,$3::bigint))
 ORDER BY c.id,c.user_id LIMIT 51) c WHERE v.user_id=$2
 ORDER BY id,user_id LIMIT 51) `+collectionSelect+` JOIN page ON page.user_id=c.user_id AND page.id=c.id ORDER BY c.id,c.user_id`, after, c.UserID, afterOwner)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	defer rows.Close()
	items := []travelCollection{}
	for rows.Next() {
		item, e := scanTravelCollection(rows)
		if e != nil {
			travelWriteError(w, e)
			return
		}
		items = append(items, item)
	}
	if rows.Err() != nil {
		travelWriteError(w, rows.Err())
		return
	}
	var next *string
	if len(items) > 50 {
		items = items[:50]
		last := items[49]
		value := fmt.Sprintf("%s:%d", last.ID, last.OwnerID)
		next = &value
	}
	httpx.JSON(w, 200, map[string]any{"collections": items, "nextCursor": next})
}

type collectionWriteInput struct {
	ID         string  `json:"id,omitempty"`
	Title      string  `json:"title"`
	Shared     *bool   `json:"shared,omitempty"`
	Visibility *string `json:"visibility,omitempty"`
	GroupID    *int64  `json:"groupId,omitempty"`
}

// An old client's shared=true explicitly means the original public mode.
// A legacy false/omitted edit never widens a new-mode restricted collection.
func normalizeCollectionScope(in collectionWriteInput) (shared bool, scope *string, group *int64, legacy bool, ok bool) {
	if in.Visibility == nil {
		if in.GroupID != nil {
			return false, nil, nil, true, false
		}
		return in.Shared != nil && *in.Shared, nil, nil, true, true
	}
	mode := strings.TrimSpace(*in.Visibility)
	if mode == "public" {
		if in.GroupID != nil || (in.Shared != nil && !*in.Shared) {
			return false, nil, nil, false, false
		}
		return true, nil, nil, false, true
	}
	if in.Shared != nil && *in.Shared {
		return false, nil, nil, false, false
	}
	switch mode {
	case "private", "friends":
		if in.GroupID != nil {
			return false, nil, nil, false, false
		}
	case "group":
		if in.GroupID == nil || *in.GroupID <= 0 {
			return false, nil, nil, false, false
		}
	default:
		return false, nil, nil, false, false
	}
	return false, &mode, in.GroupID, false, true
}

func (s *server) writeTravelCollectionScope(ctx context.Context, tx pgx.Tx, w http.ResponseWriter, owner int64, id string, in collectionWriteInput) (travelCollection, bool) {
	var v travelCollection
	shared, scope, group, legacy, valid := normalizeCollectionScope(in)
	if !valid {
		httpx.Error(w, 400, "invalid collection visibility")
		return v, false
	}
	if group != nil {
		var member bool
		err := tx.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM conversations g JOIN conversation_members m ON m.conversation_id=g.id AND m.user_id=$2 WHERE g.id=$1 AND g.type='group')`, *group, owner).Scan(&member)
		if err != nil {
			travelWriteError(w, err)
			return v, false
		}
		if !member {
			httpx.Error(w, 404, "group not found")
			return v, false
		}
	}
	_, err := tx.Exec(ctx, `INSERT INTO travel_collections(user_id,id,title,shared,visibility_scope,shared_group_id) VALUES($1,$2,$3,$4,$5,$6)
 ON CONFLICT(user_id,id) DO UPDATE SET title=EXCLUDED.title,shared=EXCLUDED.shared,
 visibility_scope=CASE WHEN $7 AND NOT EXCLUDED.shared AND travel_collections.visibility_scope IS NOT NULL THEN travel_collections.visibility_scope ELSE EXCLUDED.visibility_scope END,
 shared_group_id=CASE WHEN $7 AND NOT EXCLUDED.shared AND travel_collections.visibility_scope IS NOT NULL THEN travel_collections.shared_group_id ELSE EXCLUDED.shared_group_id END`, owner, id, in.Title, shared, scope, group, legacy)
	if err != nil {
		travelWriteError(w, err)
		return v, false
	}
	v, err = scanTravelCollection(tx.QueryRow(ctx, collectionSelect+" WHERE c.id=$1::uuid AND c.user_id=$2", id, owner))
	if err != nil {
		travelWriteError(w, err)
		return v, false
	}
	return v, true
}
