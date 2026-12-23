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
const sharedStatsSQL = `WITH visible AS (
 SELECT m.id,m.created_at,m.text FROM active_chat_messages m
 JOIN conversation_members cm ON cm.conversation_id=m.conversation_id AND cm.user_id=$2
 WHERE m.conversation_id=$1 AND COALESCE(m.channel_id,0)=$3 AND m.deleted_at IS NULL
 AND m.id>cm.cleared_through_message_id AND (cm.locked_at IS NULL OR $5::boolean)
 AND (m.channel_id IS NULL OR EXISTS(SELECT 1 FROM group_channels gc WHERE gc.id=m.channel_id AND gc.deleted_at IS NULL))
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=m.user_id) OR (b.blocked_id=$2 AND b.blocker_id=m.user_id))
), items AS (
 SELECT to_char(date_trunc('month',v.created_at AT TIME ZONE $4::text),'YYYY-MM') AS month,
 CASE WHEN a.kind IN ('image','video') THEN 'media' WHEN a.kind='audio' THEN 'audio' ELSE 'files' END AS kind,
 a.size_bytes AS bytes FROM visible v JOIN message_attachments a ON a.message_id=v.id
 UNION ALL
 SELECT to_char(date_trunc('month',v.created_at AT TIME ZONE $4::text),'YYYY-MM'),'links',0::bigint
 FROM visible v WHERE v.text ~* 'https?://'
) SELECT month,kind,COUNT(*)::bigint,SUM(bytes)::bigint FROM items GROUP BY month,kind ORDER BY month DESC,kind`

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
	if channel > 0 && !s.groupChannelExists(r.Context(), room, channel) {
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
