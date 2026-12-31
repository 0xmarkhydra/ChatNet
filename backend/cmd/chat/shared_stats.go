package main

import (
	"net/http"
	"strconv"
	"strings"
	"time"
	_ "time/tzdata"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
)

type sharedCount struct {
	Count int64 `json:"count"`
	Bytes int64 `json:"bytes"`
}
type sharedMonth struct {
	Month  string                 `json:"month"`
	Total  sharedCount            `json:"total"`
	ByKind map[string]sharedCount `json:"byKind"`
}
type sharedStats struct {
	TimeZone string                 `json:"timeZone"`
	Total    sharedCount            `json:"total"`
	ByKind   map[string]sharedCount `json:"byKind"`
	Months   []sharedMonth          `json:"months"`
}

func newSharedKindTotals() map[string]sharedCount {
	return map[string]sharedCount{"media": {}, "files": {}, "audio": {}, "links": {}}
}
func addSharedCount(current, value sharedCount) sharedCount {
	return sharedCount{current.Count + value.Count, current.Bytes + value.Bytes}
}

// Item counts are attachment-level for files/audio/media and message-level for
// links, matching the legacy link list. Each attachment belongs to one category.
// Visibility is constant for the requested channel; bounded ID ranges avoid
// per-message attachment lookups and unbounded arrays.
const sharedStatsSQL = `WITH blocked AS (
 SELECT blocked_id AS id FROM user_blocks WHERE blocker_id=$2
 UNION ALL
 SELECT blocker_id FROM user_blocks WHERE blocked_id=$2
), visible AS (
 SELECT m.id,m.created_at,m.text FROM active_chat_messages m
 JOIN conversation_members cm ON cm.conversation_id=m.conversation_id AND cm.user_id=$2
 WHERE m.conversation_id=$1 AND (m.channel_id=$3 OR ($3=0 AND m.channel_id IS NULL)) AND m.deleted_at IS NULL
 AND m.id>cm.cleared_through_message_id AND (cm.locked_at IS NULL OR $5::boolean)
 AND chat_channel_visible($1,$3,$2)
 AND NOT EXISTS(SELECT 1 FROM blocked b WHERE b.id=m.user_id)
), batches AS (
 SELECT date_trunc('month',created_at AT TIME ZONE $4::text) AS month,
 array_agg(id) AS ids,
 COUNT(*) FILTER (WHERE CASE WHEN strpos(text,'://')>0 THEN text ~* 'https?://' ELSE false END) AS links
 FROM visible GROUP BY 1,id/4096
), item_counts AS (
 SELECT b.month,a.kind,a.count,a.bytes FROM batches b CROSS JOIN LATERAL (
  SELECT CASE WHEN a.kind IN ('image','video') THEN 'media' WHEN a.kind='audio' THEN 'audio' ELSE 'files' END AS kind,
  COUNT(*)::bigint AS count,SUM(a.size_bytes) AS bytes
  FROM message_attachments a WHERE a.message_id=ANY(b.ids) GROUP BY 1
 ) a
 UNION ALL
 SELECT month,'links',links,0::numeric FROM batches WHERE links>0
) SELECT to_char(month,'YYYY-MM') AS month,kind,SUM(count)::bigint,SUM(bytes)::bigint
 FROM item_counts GROUP BY to_char(month,'YYYY-MM'),kind
 ORDER BY to_char(month,'YYYY-MM') DESC,kind`

func (s *server) sharedContentStats(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	room, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	if !s.isMember(r.Context(), room, claims.UserID) {
		httpx.Error(w, 403, "not a conversation member")
		return
	}
	if s.rejectIfConversationLocked(w, r, room, claims) || !s.allowDirectConversation(w, r, room, claims.UserID) {
		return
	}
	var channel int64
	if raw := strings.TrimSpace(r.URL.Query().Get("channelId")); raw != "" {
		v, err := strconv.ParseInt(raw, 10, 64)
		if err != nil || v < 0 {
			httpx.Error(w, 400, "invalid channel id")
			return
		}
		channel = v
	}
	if channel > 0 && !s.groupChannelVisible(r.Context(), room, channel, claims.UserID) {
		httpx.Error(w, 404, "channel not found")
		return
	}
	zone := strings.TrimSpace(r.URL.Query().Get("timeZone"))
	if zone == "" {
		zone = "UTC"
	}
	if len(zone) > 64 || zone == "Local" {
		httpx.Error(w, 400, "invalid time zone")
		return
	}
	if _, err := time.LoadLocation(zone); err != nil {
		httpx.Error(w, 400, "invalid time zone")
		return
	}
	rows, err := s.db.Query(r.Context(), sharedStatsSQL, room, claims.UserID, channel, zone, s.isChatLockUnlocked(r.Context(), claims))
	if err != nil {
		httpx.Error(w, 503, "cannot load shared statistics")
		return
	}
	defer rows.Close()
	result := sharedStats{TimeZone: zone, ByKind: newSharedKindTotals(), Months: []sharedMonth{}}
	for rows.Next() {
		var month, kind string
		var value sharedCount
		if err = rows.Scan(&month, &kind, &value.Count, &value.Bytes); err != nil {
			httpx.Error(w, 503, "cannot read shared statistics")
			return
		}
		if len(result.Months) == 0 || result.Months[len(result.Months)-1].Month != month {
			result.Months = append(result.Months, sharedMonth{Month: month, ByKind: newSharedKindTotals()})
		}
		bucket := &result.Months[len(result.Months)-1]
		bucket.ByKind[kind] = addSharedCount(bucket.ByKind[kind], value)
		bucket.Total = addSharedCount(bucket.Total, value)
		result.ByKind[kind] = addSharedCount(result.ByKind[kind], value)
		result.Total = addSharedCount(result.Total, value)
	}
	if err = rows.Err(); err != nil {
		httpx.Error(w, 503, "cannot load shared statistics")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, result)
}
