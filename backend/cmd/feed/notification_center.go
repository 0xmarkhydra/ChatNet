package main

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"net/http"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

// Source-tagged rows avoid joining independent ID sequences by bare ID.
// Resolve the newest friend event once per sender, before filtering or paging.
const notificationCenterVisiblePrefix = `WITH latest_friend_events AS (
 SELECT DISTINCT ON (sender_id) sender_id,id FROM friend_request_events WHERE recipient_id=$2
 ORDER BY sender_id,created_at DESC,id DESC
), visible AS (
 SELECT 'mention'::text AS source,m.id,m.kind,u.id AS actor_id,u.username,u.display_name,m.created_at,m.read_at,jsonb_build_object('postId',m.post_id) AS details
 FROM post_mentions m JOIN posts p ON p.id=m.post_id JOIN users u ON u.id=p.user_id
 WHERE m.user_id=$2 AND m.dismissed_at IS NULL AND ` + feedAccessSQL + `
 UNION ALL SELECT 'activity',n.id,n.kind,u.id,u.username,u.display_name,n.created_at,n.read_at,jsonb_strip_nulls(jsonb_build_object('postId',n.post_id,'conversationId',n.conversation_id,'activityId',n.activity_id,'commentId',n.comment_id))
 FROM activity_notifications n JOIN users u ON u.id=n.actor_id WHERE n.user_id=$2 AND n.dismissed_at IS NULL AND ` + activityVisibilitySQL + `
 UNION ALL SELECT 'follow',n.id,'follow',u.id,u.username,u.display_name,n.created_at,n.read_at,'{}'::jsonb
 FROM user_follow_notifications n JOIN users u ON u.id=n.actor_id WHERE n.user_id=$2 AND n.dismissed_at IS NULL AND ` + followNotificationVisibilitySQL + `
 UNION ALL SELECT 'event',n.id,n.kind,u.id,u.username,u.display_name,n.created_at,n.read_at,jsonb_build_object('eventId',n.event_id)
 FROM social_event_notifications n JOIN social_events e ON e.id=n.event_id JOIN users u ON u.id=e.creator_id WHERE n.user_id=$2 AND n.dismissed_at IS NULL AND ` + eventNotificationVisibilitySQL + `
 UNION ALL SELECT 'travel',n.id,n.kind,u.id,u.username,u.display_name,n.created_at,n.read_at,jsonb_strip_nulls(jsonb_build_object('tripId',n.trip_id,'tripOwnerId',n.trip_owner_id,'stageDay',n.stage_day))
 FROM travel_notifications n JOIN users u ON u.id=n.actor_id WHERE n.user_id=$2 AND n.dismissed_at IS NULL AND ` + travelNoticeVisibilitySQL + `
 UNION ALL SELECT 'order',n.id,'order_status',u.id,u.username,u.display_name,n.created_at,n.read_at,jsonb_build_object('orderId',n.order_id,'orderStatus',n.status)
 FROM market_order_notifications n JOIN market_orders o ON o.id=n.order_id JOIN users u ON u.id=CASE WHEN n.actor_role='buyer' THEN o.buyer_id ELSE o.seller_id END
 WHERE n.dismissed_at IS NULL AND ` + marketNoticeVisibilitySQL + `
 UNION ALL SELECT 'safety',r.id,CASE WHEN a.kind='help' THEN 'safety_help' ELSE 'safety_safe' END,u.id,u.username,u.display_name,a.created_at,r.read_at,jsonb_build_object('safetyAlertId',a.id)
 FROM safety_alert_recipients r JOIN visible_safety_alert_recipients sr ON sr.id=r.id JOIN safety_alerts a ON a.id=r.alert_id JOIN users u ON u.id=a.sender_id
 WHERE r.user_id=$2 AND r.dismissed_at IS NULL
 UNION ALL SELECT 'moderation',d.id,CASE WHEN d.appeal_state='restored' THEN 'moderation_restored' WHEN d.appeal_state='kept' THEN 'moderation_kept' ELSE 'moderation_removed' END,0::bigint,'moderation','Moderation',d.created_at,d.read_at,jsonb_build_object('moderationDecisionId',d.id,'moderationReason',d.reason,'moderationTargetType',d.target_type,'postId',CASE WHEN d.target_type='post' THEN d.target_id ELSE 0 END)
 FROM moderation_decisions d WHERE d.author_id=$2 AND d.dismissed_at IS NULL
 UNION ALL SELECT 'friend',f.id,'friend_request',u.id,u.username,u.display_name,f.created_at,f.read_at,jsonb_build_object('senderId',u.id,'friendStatus',CASE WHEN fc.status='accepted' THEN 'accepted' WHEN fc.status='pending' AND fc.requested_by=f.sender_id AND f.id=latest.id THEN 'pending' ELSE 'processed' END)
 FROM friend_request_events f JOIN users u ON u.id=f.sender_id
 LEFT JOIN latest_friend_events latest ON latest.sender_id=f.sender_id
 LEFT JOIN friend_connections fc ON fc.user_low=LEAST(f.sender_id,f.recipient_id) AND fc.user_high=GREATEST(f.sender_id,f.recipient_id)
 WHERE f.recipient_id=$2
), accessible AS `

const notificationCenterAccessible = `(
 SELECT * FROM visible v WHERE NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=v.actor_id) OR (b.blocked_id=$2 AND b.blocker_id=v.actor_id))
)`

const notificationCenterVisible = notificationCenterVisiblePrefix + notificationCenterAccessible

// Let the planner prune unused payloads from the count and avoid materializing large histories.
const notificationCenterListVisible = notificationCenterVisiblePrefix + `NOT MATERIALIZED ` + notificationCenterAccessible

const notificationCenterFilter = `($1='all' OR ($1='unread' AND read_at IS NULL) OR ($1='friends' AND source='friend') OR ($1='travel' AND source='travel'))`

var notificationSources = []struct{ source, table string }{
	{"mention", "post_mentions"}, {"activity", "activity_notifications"}, {"follow", "user_follow_notifications"},
	{"event", "social_event_notifications"}, {"travel", "travel_notifications"}, {"order", "market_order_notifications"},
	{"safety", "safety_alert_recipients"}, {"moderation", "moderation_decisions"}, {"friend", "friend_request_events"},
}

var notificationCenterMarkReadSQL = buildNotificationCenterMarkReadSQL()

// The source descriptors and filter are static. Build the same statement once
// instead of reconstructing nine identical clauses on every read request.
// Fixed table names and source-plus-ID joins still use the scoped visible snapshot.
func buildNotificationCenterMarkReadSQL() string {
	clauses := make([]string, 0, len(notificationSources))
	sums := make([]string, 0, len(notificationSources))
	filter := strings.ReplaceAll(strings.ReplaceAll(notificationCenterFilter, "read_at", "v.read_at"), "source", "v.source")
	for i, v := range notificationSources {
		c := fmt.Sprintf("marked%d", i)
		clauses = append(clauses, fmt.Sprintf("%s AS (UPDATE %s n SET read_at=COALESCE(n.read_at,NOW()) FROM accessible v WHERE v.source='%s' AND n.id=v.id AND ($3='' OR v.source=$3) AND ($4::bigint=0 OR v.id=$4) AND %s RETURNING n.id)", c, v.table, v.source, filter))
		sums = append(sums, "(SELECT count(*) FROM "+c+")")
	}
	return notificationCenterVisible + ", " + strings.Join(clauses, ",") + " SELECT " + strings.Join(sums, "+")
}

type notificationCursor struct {
	CreatedAt time.Time
	Source    string
	ID        int64
}

func validCenterSource(v string) bool {
	for _, s := range notificationSources {
		if s.source == v {
			return true
		}
	}
	return false
}
func encodeNotificationCursor(v notificationCursor) string {
	b, _ := json.Marshal(v)
	return base64.RawURLEncoding.EncodeToString(b)
}
func decodeNotificationCursor(raw string) (notificationCursor, error) {
	var v notificationCursor
	if len(raw) > 512 {
		return v, fmt.Errorf("invalid cursor")
	}
	b, e := base64.RawURLEncoding.DecodeString(raw)
	if e != nil {
		return v, e
	}
	if e = json.Unmarshal(b, &v); e != nil || v.CreatedAt.IsZero() || v.ID < 1 || !validCenterSource(v.Source) {
		return v, fmt.Errorf("invalid cursor")
	}
	return v, nil
}

func notificationFilter(w http.ResponseWriter, r *http.Request) (string, bool) {
	filter := strings.TrimSpace(r.URL.Query().Get("filter"))
	if filter == "" {
		filter = "all"
	}
	switch filter {
	case "all", "unread", "friends", "travel":
		return filter, true
	}
	httpx.Error(w, 400, "invalid notification filter")
	return "", false
}
func (s *server) notificationCenter(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	filter, ok := notificationFilter(w, r)
	if !ok {
		return
	}
	limit := 30
	if r.URL.Query().Has("limit") {
		var e error
		limit, e = strconv.Atoi(r.URL.Query().Get("limit"))
		if e != nil || limit < 1 || limit > 100 {
			httpx.Error(w, 400, "invalid limit")
			return
		}
	}
	var cursor notificationCursor
	var before *time.Time
	if raw := r.URL.Query().Get("cursor"); raw != "" {
		var e error
		cursor, e = decodeNotificationCursor(raw)
		if e != nil {
			httpx.Error(w, 400, "invalid cursor")
			return
		}
		before = &cursor.CreatedAt
	}
	ctx := r.Context()
	tx, e := s.db.BeginTx(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly})
	if e != nil {
		httpx.Error(w, 503, "cannot load notifications")
		return
	}
	defer tx.Rollback(ctx)
	var all, friends, travel int64
	rows, e := tx.Query(ctx, notificationCenterListVisible+`, counts AS (
 SELECT count(*) FILTER(WHERE read_at IS NULL) AS unread_all,
        count(*) FILTER(WHERE read_at IS NULL AND source='friend') AS unread_friends,
        count(*) FILTER(WHERE read_at IS NULL AND source='travel') AS unread_travel FROM accessible
), page AS (
 SELECT source,id,kind,actor_id,username,display_name,created_at,read_at,details
 FROM accessible WHERE `+notificationCenterFilter+` AND ($3::timestamptz IS NULL OR (created_at,source,id)<($3,$4,$5))
 ORDER BY created_at DESC,source DESC,id DESC LIMIT $6
)
 SELECT counts.unread_all,counts.unread_friends,counts.unread_travel,
        COALESCE(page.source,''),COALESCE(page.id,0),COALESCE(page.kind,''),COALESCE(page.actor_id,0),
        COALESCE(page.username,''),COALESCE(page.display_name,''),COALESCE(page.created_at,'epoch'::timestamptz),page.read_at,COALESCE(page.details,'{}'::jsonb)
 FROM counts LEFT JOIN page ON TRUE ORDER BY page.created_at DESC,page.source DESC,page.id DESC`, filter, claims.UserID, before, cursor.Source, cursor.ID, limit+1)
	if e != nil {
		httpx.Error(w, 503, "cannot load notifications")
		return
	}
	type entry struct {
		cursor notificationCursor
		actor  int64
		value  map[string]any
	}
	items := []entry{}
	targets := []int64{}
	for rows.Next() {
		var v entry
		var kind, username, display string
		var readAt *time.Time
		var details []byte
		if e = rows.Scan(&all, &friends, &travel, &v.cursor.Source, &v.cursor.ID, &kind, &v.actor, &username, &display, &v.cursor.CreatedAt, &readAt, &details); e != nil {
			rows.Close()
			httpx.Error(w, 503, "cannot read notifications")
			return
		}
		if v.cursor.Source == "" {
			continue
		}
		if e = json.Unmarshal(details, &v.value); e != nil {
			rows.Close()
			httpx.Error(w, 503, "cannot read notifications")
			return
		}
		v.value["source"] = v.cursor.Source
		v.value["id"] = v.cursor.ID
		v.value["kind"] = kind
		v.value["author"] = username
		v.value["authorDisplayName"] = display
		v.value["createdAt"] = v.cursor.CreatedAt
		v.value["readAt"] = readAt
		items = append(items, v)
	}
	e = rows.Err()
	rows.Close()
	if e != nil {
		httpx.Error(w, 503, "cannot load notifications")
		return
	}
	var next *string
	if len(items) > limit {
		items = items[:limit]
		v := encodeNotificationCursor(items[len(items)-1].cursor)
		next = &v
	}
	for _, v := range items {
		if v.cursor.Source == "friend" {
			targets = append(targets, v.actor)
		}
	}
	counts, e := database.MutualFriendsCounts(ctx, tx, claims.UserID, targets)
	if e != nil {
		httpx.Error(w, 503, "cannot load notifications")
		return
	}
	result := make([]map[string]any, len(items))
	for i, v := range items {
		if v.cursor.Source == "friend" {
			v.value["mutualFriendsCount"] = counts[v.actor]
		}
		result[i] = v.value
	}
	if e = tx.Commit(ctx); e != nil {
		httpx.Error(w, 503, "cannot load notifications")
		return
	}
	httpx.JSON(w, 200, map[string]any{"items": result, "nextCursor": next, "unreadCounts": map[string]int64{"all": all, "unread": all, "friends": friends, "travel": travel}})
}

func (s *server) readNotificationCenter(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	filter, ok := notificationFilter(w, r)
	if !ok {
		return
	}
	source := r.PathValue("source")
	var id int64
	if source != "" {
		if !validCenterSource(source) {
			httpx.Error(w, 400, "invalid notification source")
			return
		}
		id, ok = feedID(w, r.PathValue("id"))
		if !ok {
			return
		}
	}
	var n int64
	e := s.db.QueryRow(r.Context(), notificationCenterMarkReadSQL, filter, claims.UserID, source, id).Scan(&n)
	if e != nil {
		httpx.Error(w, 503, "cannot update notification")
		return
	}
	if source != "" && n == 0 {
		httpx.Error(w, 404, "notification not found")
		return
	}
	s.publishFeedNotificationUpdate(context.WithoutCancel(r.Context()), []int64{claims.UserID})
	w.WriteHeader(http.StatusNoContent)
}
