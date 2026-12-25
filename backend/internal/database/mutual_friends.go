package database

import (
	"context"

	"github.com/jackc/pgx/v5"
)

// Both query shapes share the exact viewer-side filters and edge selection.
const mutualFriendsPrefixSQL = `WITH viewer_blocks AS MATERIALIZED (
 SELECT blocked_id AS id FROM user_blocks WHERE blocker_id=$2
 UNION ALL SELECT blocker_id AS id FROM user_blocks WHERE blocked_id=$2
), page AS MATERIALIZED (
 SELECT DISTINCT c.id FROM unnest($1::bigint[]) c(id)
 WHERE c.id>0 AND c.id<>$2
 AND c.id NOT IN (SELECT id FROM viewer_blocks)
), my_edges AS (
 SELECT user_high AS id FROM friend_connections WHERE user_low=$2 AND status='accepted'
 UNION ALL SELECT user_low AS id FROM friend_connections WHERE user_high=$2 AND status='accepted'
), my_friends AS MATERIALIZED (
 SELECT my_edges.id FROM my_edges
 WHERE my_edges.id NOT IN (SELECT id FROM viewer_blocks)
), page_edges AS (
 SELECT f.user_low AS target,f.user_high AS mutual FROM friend_connections f JOIN page p ON p.id=f.user_low WHERE f.status='accepted'
 UNION ALL SELECT f.user_high AS target,f.user_low AS mutual FROM friend_connections f JOIN page p ON p.id=f.user_high WHERE f.status='accepted'
), counts AS (
`

// MutualFriendsSQL counts accepted connections to the same visible friends,
// once for the selected page. Self and blocked targets are omitted; visible
// targets without a mutual friend have a real zero. The non-null block set
// is shared by both viewer-side filters; the target-mutual check stays separate.
const MutualFriendsSQL = mutualFriendsPrefixSQL + ` SELECT e.target,COUNT(*) AS n FROM page_edges e JOIN my_friends m ON m.id=e.mutual
 WHERE` + mutualFriendsBlockFilterSQL

// Canonical accepted pairs make my_friends unique. For large unpaginated
// lists, hashed membership avoids repeated CTE scans on generic plans.
const mutualFriendsLargePageSQL = mutualFriendsPrefixSQL + ` SELECT e.target,COUNT(*) AS n FROM page_edges e
 WHERE (e.mutual IN (SELECT id FROM my_friends)) IS TRUE
 AND` + mutualFriendsBlockFilterSQL

const mutualFriendsBlockFilterSQL = ` NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
 (b.blocker_id=e.target AND b.blocked_id=e.mutual) OR (b.blocker_id=e.mutual AND b.blocked_id=e.target))
 GROUP BY e.target
)
SELECT page.id,COALESCE(counts.n,0) FROM page LEFT JOIN counts ON counts.target=page.id`

func MutualFriendsCounts(ctx context.Context, db interface {
	Query(context.Context, string, ...any) (pgx.Rows, error)
}, viewer int64, page []int64) (map[int64]*int64, error) {
	counts := make(map[int64]*int64, len(page))
	if len(page) == 0 {
		return counts, nil
	}
	query := MutualFriendsSQL
	// Normal paginated callers request at most 100 targets.
	if len(page) > 100 {
		query = mutualFriendsLargePageSQL
	}
	rows, e := db.Query(ctx, query, page, viewer)
	if e != nil {
		return nil, e
	}
	defer rows.Close()
	for rows.Next() {
		var id, n int64
		if e = rows.Scan(&id, &n); e != nil {
			return nil, e
		}
		counts[id] = &n
	}
	if e = rows.Err(); e != nil {
		return nil, e
	}
	return counts, nil
}
