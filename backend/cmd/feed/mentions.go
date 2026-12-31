package main

import (
	"context"
	"fmt"
	"log"
	"net/http"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/onesignalx"
	"chatnet/internal/redisx"
	"github.com/jackc/pgx/v5"
)

func cutMentionLine(content string) (line, rest string) {
	line, rest, hasLF := strings.Cut(content, "\n")
	if hasLF {
		// Match normalization of CRLF, leaving standalone CR untouched.
		line = strings.TrimSuffix(line, "\r")
	}
	return line, rest
}

// validMentionUsername preserves the existing 1–64 character ASCII tag format.
func validMentionUsername(value string) bool {
	if len(value) < 1 || len(value) > 64 {
		return false
	}
	for i := 0; i < len(value); i++ {
		c := value[i]
		if !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '_' || c == '.' || c == '-') {
			return false
		}
	}
	return true
}

// Only the explicit, serialized tag line at the start of a post produces
// notifications. Ordinary @mentions in the body are not implicit tags.
func taggedUsernames(content string) []string {
	line, rest := cutMentionLine(content)
	if strings.HasPrefix(line, "\U0001F4CD ") {
		line, _ = cutMentionLine(rest)
	}
	raw, ok := strings.CutPrefix(line, "\U0001F465 C\u00f9ng v\u1edbi ")
	if !ok {
		return nil
	}
	count := strings.Count(raw, ",") + 1
	if count > 10 {
		return nil
	}
	seen := make(map[string]bool, count)
	result := make([]string, 0, count)
	for item := range strings.SplitSeq(raw, ",") {
		item = strings.TrimSpace(item)
		if !strings.HasPrefix(item, "@") || !validMentionUsername(item[1:]) {
			return nil
		}
		username := strings.ToLower(item[1:])
		if !seen[username] {
			seen[username] = true
			result = append(result, username)
		}
	}
	return result
}

// syncPostMentions runs in the same database transaction as post creation/edit.
// Only accepted friends who can see the post and have not blocked each other
// receive alerts. Repeated edits and duplicates never notify twice.
func (s *server) syncPostMentions(ctx context.Context, tx pgx.Tx, postID, authorID int64, content, visibility string) ([]int64, error) {
	recipients := []int64{}
	usernames := taggedUsernames(content)
	if visibility != "private" && len(usernames) > 0 {
		rows, err := tx.Query(ctx, `
            SELECT u.id FROM users u
            WHERE lower(u.username) = ANY($1::text[])
              AND u.id <> $2
              AND EXISTS(
                SELECT 1 FROM friend_connections f
                WHERE f.user_low=LEAST($2,u.id)
                  AND f.user_high=GREATEST($2,u.id)
                  AND f.status='accepted'
              )
              AND NOT EXISTS(
                SELECT 1 FROM user_blocks b
                WHERE (b.blocker_id=$2 AND b.blocked_id=u.id)
                   OR (b.blocker_id=u.id AND b.blocked_id=$2)
              )
        `, usernames, authorID)
		if err != nil {
			return nil, err
		}
		for rows.Next() {
			var id int64
			if err := rows.Scan(&id); err != nil {
				rows.Close()
				return nil, err
			}
			recipients = append(recipients, id)
		}
		if err := rows.Err(); err != nil {
			rows.Close()
			return nil, err
		}
		rows.Close()
	}
	if _, err := tx.Exec(ctx,
		`DELETE FROM post_mentions WHERE post_id=$1 AND kind='mention' AND NOT (user_id = ANY($2::bigint[]))`,
		postID, recipients); err != nil {
		return nil, err
	}
	if len(recipients) == 0 {
		return nil, nil
	}

	rows, err := tx.Query(ctx, `
        INSERT INTO post_mentions(post_id,user_id)
        SELECT $1, recipient FROM unnest($2::bigint[]) AS recipient
        ON CONFLICT(post_id,user_id) DO NOTHING
        RETURNING user_id
    `, postID, recipients)
	if err != nil {
		return nil, err
	}
	added := []int64{}
	for rows.Next() {
		var id int64
		if err := rows.Scan(&id); err != nil {
			rows.Close()
			return nil, err
		}
		added = append(added, id)
	}
	if err := rows.Err(); err != nil {
		rows.Close()
		return nil, err
	}
	rows.Close()
	return added, nil
}

type postMention struct {
	Kind                 string     `json:"kind"`
	ID                   int64      `json:"id"`
	PostID               int64      `json:"postId"`
	ConversationID       int64      `json:"conversationId,omitempty"`
	ActivityID           int64      `json:"activityId,omitempty"`
	EventID              int64      `json:"eventId,omitempty"`
	TripID               string     `json:"tripId,omitempty"`
	TripOwnerID          int64      `json:"tripOwnerId,omitempty"`
	StageDay             string     `json:"stageDay,omitempty"`
	OrderID              int64      `json:"orderId,omitempty"`
	OrderStatus          string     `json:"orderStatus,omitempty"`
	CommentID            int64      `json:"commentId,omitempty"`
	SafetyAlertID        int64      `json:"safetyAlertId,omitempty"`
	ModerationDecisionID int64      `json:"moderationDecisionId,omitempty"`
	ModerationReason     string     `json:"moderationReason,omitempty"`
	ModerationTargetType string     `json:"moderationTargetType,omitempty"`
	Author               string     `json:"author"`
	AuthorDisplayName    string     `json:"authorDisplayName"`
	CreatedAt            time.Time  `json:"createdAt"`
	ReadAt               *time.Time `json:"readAt,omitempty"`
}

func (s *server) listPostMentions(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	rows, err := s.db.Query(r.Context(), `
        WITH visible AS (
        SELECT m.id, m.post_id, u.username, u.display_name, m.created_at, m.read_at, m.kind
        FROM post_mentions m
        JOIN posts p ON p.id=m.post_id
        JOIN users u ON u.id=p.user_id
        WHERE m.user_id=$1 AND m.dismissed_at IS NULL AND `+feedAccessSQL+`
        UNION ALL
        SELECT n.id, COALESCE(n.post_id,0), u.username, u.display_name, n.created_at, n.read_at, n.kind
        FROM activity_notifications n JOIN users u ON u.id=n.actor_id
        WHERE n.user_id=$1 AND n.dismissed_at IS NULL AND `+activityVisibilitySQL+`
        UNION ALL
        SELECT n.id, 0::bigint, u.username, u.display_name, n.created_at, n.read_at, 'follow'
        FROM user_follow_notifications n JOIN users u ON u.id=n.actor_id
        WHERE n.user_id=$1 AND n.dismissed_at IS NULL AND `+followNotificationVisibilitySQL+`
        UNION ALL
        SELECT n.id,0::bigint,u.username,u.display_name,n.created_at,n.read_at,n.kind
        FROM social_event_notifications n JOIN social_events e ON e.id=n.event_id JOIN users u ON u.id=e.creator_id
        WHERE n.user_id=$1 AND n.dismissed_at IS NULL AND `+eventNotificationVisibilitySQL+`
        UNION ALL
        SELECT n.id,0::bigint,u.username,u.display_name,n.created_at,n.read_at,n.kind
        FROM travel_notifications n JOIN users u ON u.id=n.actor_id WHERE n.user_id=$1 AND n.dismissed_at IS NULL AND `+travelNoticeVisibilitySQL+`
        UNION ALL
        SELECT n.id,0::bigint,u.username,u.display_name,n.created_at,n.read_at,'order_status'
        FROM market_order_notifications n JOIN market_orders o ON o.id=n.order_id
        JOIN users u ON u.id=CASE WHEN n.actor_role='buyer' THEN o.buyer_id ELSE o.seller_id END
        WHERE n.dismissed_at IS NULL AND `+marketNoticeVisibilitySQL+`
        UNION ALL
        SELECT r.id,0::bigint,u.username,u.display_name,a.created_at,r.read_at,CASE WHEN a.kind='help' THEN 'safety_help' ELSE 'safety_safe' END
        FROM safety_alert_recipients r JOIN visible_safety_alert_recipients sr ON sr.id=r.id JOIN safety_alerts a ON a.id=r.alert_id JOIN users u ON u.id=a.sender_id
        WHERE r.user_id=$1 AND r.dismissed_at IS NULL
        UNION ALL
        SELECT d.id,CASE WHEN d.target_type='post' THEN d.target_id ELSE 0 END,'moderation','Moderation',d.created_at,d.read_at,
          CASE WHEN d.appeal_state='restored' THEN 'moderation_restored' WHEN d.appeal_state='kept' THEN 'moderation_kept' ELSE 'moderation_removed' END
        FROM moderation_decisions d WHERE d.author_id=$1 AND d.dismissed_at IS NULL
        )
        SELECT v.id, v.post_id, v.username, v.display_name, v.created_at, v.read_at, v.kind,
          COALESCE(n.conversation_id,0), COALESCE(n.activity_id,0), COALESCE(n.comment_id,0), COALESCE(sr.alert_id,0),COALESCE(d.id,0),COALESCE(d.reason,''),COALESCE(d.target_type,''),COALESCE(en.event_id,0),COALESCE(tn.trip_id::text,''),COALESCE(tn.trip_owner_id,0),COALESCE(tn.stage_day::text,''),COALESCE(mn.order_id,0),COALESCE(mn.status,'')
        FROM visible v LEFT JOIN activity_notifications n ON n.id=v.id LEFT JOIN safety_alert_recipients sr ON sr.id=v.id LEFT JOIN moderation_decisions d ON d.id=v.id AND d.author_id=$1 LEFT JOIN social_event_notifications en ON en.id=v.id LEFT JOIN travel_notifications tn ON tn.id=v.id LEFT JOIN market_order_notifications mn ON mn.id=v.id
        WHERE v.read_at IS NULL OR v.id IN (SELECT id FROM visible ORDER BY id DESC LIMIT 50)
        ORDER BY v.id DESC
    `, claims.UserID, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load post mentions")
		return
	}
	defer rows.Close()
	items := []postMention{}
	for rows.Next() {
		var item postMention
		if err := rows.Scan(&item.ID, &item.PostID, &item.Author,
			&item.AuthorDisplayName, &item.CreatedAt, &item.ReadAt, &item.Kind,
			&item.ConversationID, &item.ActivityID, &item.CommentID, &item.SafetyAlertID, &item.ModerationDecisionID, &item.ModerationReason, &item.ModerationTargetType, &item.EventID, &item.TripID, &item.TripOwnerID, &item.StageDay, &item.OrderID, &item.OrderStatus); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot read post mention")
			return
		}
		items = append(items, item)
	}
	if rows.Err() != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot list post mentions")
		return
	}
	httpx.JSON(w, http.StatusOK, items)
}

func (s *server) readPostMention(w http.ResponseWriter, r *http.Request) {
	s.updateNotificationState(w, r, "read", false)
}

// Publish invalidation without exposing any post data to the event stream.
func (s *server) publishFeedNotificationUpdate(ctx context.Context, recipients []int64) {
	if s.redis == nil {
		return
	}
	for _, id := range recipients {
		if err := redisx.PublishRealtime(ctx, s.redis, id, `{"type":"feed.notification.updated","conversationId":0}`); err != nil {
			log.Printf("feed notification invalidation failed: %v", err)
		}
	}
}

func (s *server) pushPostMentions(postID int64, authorName string, recipients []int64) {
	s.pushPostActivity(postID, "post.mention", recipients, authorName)
}

func (s *server) pushPostActivity(postID int64, kind string, recipients []int64, args ...string) {
	if len(recipients) == 0 {
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	s.publishFeedNotificationUpdate(ctx, recipients)
	cancel()
	if s.push == nil || !s.push.Configured() {
		return
	}
	ids := append([]int64(nil), recipients...)
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
		defer cancel()
		err := s.push.SendForUsers(ctx, s.db, ids, onesignalx.PostActivity, onesignalx.Notification{
			Title: "ChatNet", MessageKey: kind, Args: args,
			URL:  fmt.Sprintf("https://chat.codelocal.cloud/?tab=feed&post=%d", postID),
			Data: map[string]any{"type": kind, "postId": postID},
		})
		if err != nil {
			log.Printf("post activity push failed: %T", err)
		}
	}()
}
