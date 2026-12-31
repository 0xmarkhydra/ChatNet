package main

import (
	"chatnet/internal/onesignalx"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net/http"
	"slices"
	"strings"
	"time"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

type groupActivity struct {
	ID                  int64      `json:"id"`
	Kind                string     `json:"kind"`
	Title               string     `json:"title"`
	Body                string     `json:"body"`
	Options             []string   `json:"options"`
	Counts              []int      `json:"counts"`
	MyVote              *int       `json:"myVote"`
	MyVotes             []int      `json:"myVotes"`
	MultipleChoice      bool       `json:"multipleChoice"`
	Anonymous           bool       `json:"anonymous"`
	ClosesAt            *time.Time `json:"closesAt,omitempty"`
	Closed              bool       `json:"closed"`
	ScheduledAt         *time.Time `json:"scheduledAt,omitempty"`
	RemindBeforeMinutes int        `json:"remindBeforeMinutes"`
	PinnedAt            *time.Time `json:"pinnedAt,omitempty"`
	CreatorName         string     `json:"creatorName"`
	CreatedAt           time.Time  `json:"createdAt"`
}

type groupActivityEvent struct {
	ID         int64     `json:"id"`
	ActivityID int64     `json:"activityId"`
	Kind       string    `json:"kind"`
	ActorName  string    `json:"actorName"`
	CreatedAt  time.Time `json:"createdAt"`
}

type newGroupActivity struct {
	Kind                string     `json:"kind"`
	Title               string     `json:"title"`
	Body                string     `json:"body"`
	Options             []string   `json:"options"`
	ScheduledAt         *time.Time `json:"scheduledAt"`
	RemindBeforeMinutes int        `json:"remindBeforeMinutes"`
	Pin                 bool       `json:"pin"`
	MultipleChoice      bool       `json:"multipleChoice"`
	Anonymous           bool       `json:"anonymous"`
	ClosesAt            *time.Time `json:"closesAt"`
}

func validGroupActivity(v *newGroupActivity, now func() time.Time) bool {
	if v.Kind != "poll" && (v.MultipleChoice || v.Anonymous || v.ClosesAt != nil) {
		return false
	}
	if v.ClosesAt != nil && !v.ClosesAt.After(now()) {
		return false
	}
	switch v.RemindBeforeMinutes {
	case 0, 10, 30, 60, 1440:
	default:
		return false
	}
	if v.Kind != "reminder" && v.RemindBeforeMinutes != 0 {
		return false
	}
	v.Title = strings.TrimSpace(v.Title)
	v.Body = strings.TrimSpace(v.Body)
	if v.Title == "" {
		switch v.Kind {
		case "poll":
			v.Title = "Bình chọn"
		case "note":
			v.Title = "Ghi chú"
		case "reminder":
			v.Title = "Nhắc hẹn"
		}
	}
	if utf8.RuneCountInString(v.Title) == 0 || utf8.RuneCountInString(v.Title) > 200 || utf8.RuneCountInString(v.Body) > 5000 {
		return false
	}
	switch v.Kind {
	case "poll":
		if len(v.Options) < 2 || len(v.Options) > 10 || v.ScheduledAt != nil {
			return false
		}
		used := make(map[string]bool, len(v.Options))
		for i, option := range v.Options {
			option = strings.TrimSpace(option)
			normalized := strings.ToLower(option)
			if option == "" || utf8.RuneCountInString(option) > 120 || used[normalized] {
				return false
			}
			used[normalized] = true
			v.Options[i] = option
		}
	case "note":
		if v.Body == "" || len(v.Options) != 0 || v.ScheduledAt != nil {
			return false
		}
	case "reminder":
		if len(v.Options) != 0 || v.ScheduledAt == nil || !v.ScheduledAt.After(now()) {
			return false
		}
	default:
		return false
	}
	return true
}

// Lock the parent before membership, matching governance and pin writes.
func groupActivityMemberTx(ctx context.Context, tx pgx.Tx, conversationID, userID int64) error {
	var parent int64
	if err := tx.QueryRow(ctx, `SELECT id FROM conversations WHERE id=$1 AND type='group' FOR SHARE`, conversationID).Scan(&parent); err != nil {
		return err
	}
	var role string
	return tx.QueryRow(ctx, `SELECT cm.role FROM conversation_members cm
        JOIN conversations c ON c.id=cm.conversation_id AND c.type='group'
        WHERE cm.conversation_id=$1 AND cm.user_id=$2 FOR SHARE OF cm`,
		conversationID, userID).Scan(&role)
}

func (s *server) listGroupActivities(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	if _, err := s.groupRole(r.Context(), id, claims.UserID); err != nil {
		httpx.Error(w, 403, "not a group member")
		return
	}
	if s.rejectIfConversationLocked(w, r, id, claims) {
		return
	}
	activities := make([]groupActivity, 0)
	rows, err := s.db.Query(r.Context(), `SELECT a.id,a.kind,a.title,a.body,a.options,a.scheduled_at,a.remind_before_minutes,a.pinned_at,a.created_at,a.poll_multiple_choice,a.poll_anonymous,a.poll_closes_at,
        (a.poll_closed_at IS NOT NULL OR COALESCE(a.poll_closes_at<=NOW(),FALSE)),
        COALESCE(NULLIF(u.display_name,''),u.username,'Thành viên đã rời')
        FROM group_activities a LEFT JOIN users u ON u.id=a.creator_id
        WHERE a.conversation_id=$1 AND a.reminder_cancelled_at IS NULL AND a.id IN (
          SELECT id FROM (SELECT id FROM group_activities WHERE conversation_id=$1 ORDER BY id DESC LIMIT 200) recent
          UNION
          SELECT activity_id FROM (SELECT activity_id FROM group_activity_events WHERE conversation_id=$1 ORDER BY id DESC LIMIT 200) recent_events
          UNION
          SELECT id FROM (SELECT id FROM group_activities WHERE conversation_id=$1 AND pinned_at IS NOT NULL ORDER BY pinned_at DESC LIMIT 100) pinned)
        AND NOT EXISTS (
          SELECT 1 FROM user_blocks b WHERE
          (b.blocker_id=$2 AND b.blocked_id=a.creator_id) OR
          (b.blocked_id=$2 AND b.blocker_id=a.creator_id))
        ORDER BY a.pinned_at DESC NULLS LAST, a.id DESC LIMIT 400`, id, claims.UserID)
	if err != nil {
		httpx.Error(w, 500, "cannot load group activities")
		return
	}
	for rows.Next() {
		var a groupActivity
		var raw []byte
		if err = rows.Scan(&a.ID, &a.Kind, &a.Title, &a.Body, &raw, &a.ScheduledAt, &a.RemindBeforeMinutes, &a.PinnedAt, &a.CreatedAt, &a.MultipleChoice, &a.Anonymous, &a.ClosesAt, &a.Closed, &a.CreatorName); err != nil {
			break
		}
		if err = json.Unmarshal(raw, &a.Options); err != nil {
			break
		}
		a.Counts = make([]int, len(a.Options))
		a.MyVotes = []int{}
		activities = append(activities, a)
	}
	if err == nil {
		err = rows.Err()
	}
	rows.Close()
	if err != nil {
		httpx.Error(w, 500, "cannot load group activities")
		return
	}
	byID := make(map[int64]*groupActivity, len(activities))
	for i := range activities {
		byID[activities[i].ID] = &activities[i]
	}
	// Both block IDs are non-null; materialize the viewer set instead of checking four correlated predicates per vote.
	voteRows, err := s.db.Query(r.Context(), `WITH blocked AS MATERIALIZED (
        SELECT blocked_id AS id FROM user_blocks WHERE blocker_id=$2
        UNION SELECT blocker_id FROM user_blocks WHERE blocked_id=$2
        )
        SELECT v.activity_id,choice.option_index,count(*)::int,
        bool_or(v.user_id=$2) FROM group_activity_votes v
        JOIN group_activities a ON a.id=v.activity_id
        CROSS JOIN LATERAL unnest(COALESCE(v.option_indices,ARRAY[v.option_index::integer])) AS choice(option_index)
        WHERE a.conversation_id=$1 AND a.reminder_cancelled_at IS NULL AND a.id IN (
          SELECT id FROM (SELECT id FROM group_activities WHERE conversation_id=$1 ORDER BY id DESC LIMIT 200) recent
          UNION
          SELECT activity_id FROM (SELECT activity_id FROM group_activity_events WHERE conversation_id=$1 ORDER BY id DESC LIMIT 200) recent_events
          UNION
          SELECT id FROM (SELECT id FROM group_activities WHERE conversation_id=$1 AND pinned_at IS NOT NULL ORDER BY pinned_at DESC LIMIT 100) pinned)
        AND (a.creator_id IS NULL OR a.creator_id NOT IN (SELECT id FROM blocked))
        AND v.user_id NOT IN (SELECT id FROM blocked)
        GROUP BY v.activity_id,choice.option_index ORDER BY v.activity_id,choice.option_index`, id, claims.UserID)
	if err != nil {
		httpx.Error(w, 500, "cannot load votes")
		return
	}
	for voteRows.Next() {
		var activityID int64
		var index, count int
		var mine bool
		if err = voteRows.Scan(&activityID, &index, &count, &mine); err != nil {
			break
		}
		if item := byID[activityID]; item != nil && index >= 0 && index < len(item.Counts) {
			item.Counts[index] = count
			if mine {
				item.MyVotes = append(item.MyVotes, index)
				if item.MyVote == nil {
					selected := index
					item.MyVote = &selected
				}
			}
		}
	}
	if err == nil {
		err = voteRows.Err()
	}
	voteRows.Close()
	if err != nil {
		httpx.Error(w, 500, "cannot load votes")
		return
	}

	events := make([]groupActivityEvent, 0)
	eventRows, err := s.db.Query(r.Context(), `SELECT e.id,e.activity_id,e.kind,
        COALESCE(NULLIF(u.display_name,''),u.username,'Thành viên đã rời'),e.created_at
        FROM group_activity_events e LEFT JOIN users u ON u.id=e.actor_id
        JOIN group_activities a ON a.id=e.activity_id
        WHERE e.conversation_id=$1 AND a.reminder_cancelled_at IS NULL
        AND NOT (a.poll_anonymous AND e.kind IN ('voted','vote_changed')) AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE
          (b.blocker_id=$2 AND b.blocked_id=e.actor_id) OR (b.blocked_id=$2 AND b.blocker_id=e.actor_id)
          OR (b.blocker_id=$2 AND b.blocked_id=a.creator_id) OR (b.blocked_id=$2 AND b.blocker_id=a.creator_id))
        ORDER BY e.id DESC LIMIT 200`, id, claims.UserID)
	if err != nil {
		httpx.Error(w, 500, "cannot load activity events")
		return
	}
	for eventRows.Next() {
		var e groupActivityEvent
		if err = eventRows.Scan(&e.ID, &e.ActivityID, &e.Kind, &e.ActorName, &e.CreatedAt); err != nil {
			break
		}
		events = append(events, e)
	}
	if err == nil {
		err = eventRows.Err()
	}
	eventRows.Close()
	if err != nil {
		httpx.Error(w, 500, "cannot load activity events")
		return
	}
	httpx.JSON(w, 200, map[string]any{"activities": activities, "events": events})
}

func (s *server) createGroupActivity(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var body newGroupActivity
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, 16384)).Decode(&body) != nil || !validGroupActivity(&body, time.Now) {
		httpx.Error(w, 400, "invalid activity")
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 500, "cannot create activity")
		return
	}
	defer tx.Rollback(r.Context())
	role, cfg, err := groupGovernanceTx(r.Context(), tx, id, claims.UserID, true)
	if err != nil || !groupPermission(role, cfg, "send") {
		httpx.Error(w, 403, "group send permission required")
		return
	}
	if body.Pin && !groupPermission(role, cfg, "pin") {
		httpx.Error(w, 403, "group pin permission required")
		return
	}
	if body.Options == nil {
		body.Options = []string{}
	}
	options, _ := json.Marshal(body.Options)
	var activityID int64
	err = tx.QueryRow(r.Context(), `INSERT INTO group_activities
        (conversation_id,creator_id,kind,title,body,options,scheduled_at,pinned_at,pinned_by,remind_before_minutes,poll_multiple_choice,poll_anonymous,poll_closes_at)
        VALUES($1,$2,$3,$4,$5,$6,$7,
          CASE WHEN $8::boolean THEN NOW() ELSE NULL END,
          CASE WHEN $8::boolean THEN $2::bigint ELSE NULL END,$9,$10,$11,$12) RETURNING id`,
		id, claims.UserID, body.Kind, body.Title, body.Body, options, body.ScheduledAt, body.Pin, body.RemindBeforeMinutes, body.MultipleChoice, body.Anonymous, body.ClosesAt).Scan(&activityID)
	if err == nil {
		_, err = tx.Exec(r.Context(), `INSERT INTO group_activity_events
            (conversation_id,activity_id,actor_id,kind) VALUES ($1,$2,$3,'created')`,
			id, activityID, claims.UserID)
	}
	var recipients []int64
	if err == nil {
		recipients, err = insertGroupActivityNotifications(r.Context(), tx, id, activityID, claims.UserID, "group_activity")
	}
	if err == nil {
		err = tx.Commit(r.Context())
	}
	if err != nil {
		log.Printf("create group activity failed: %v", err)
		httpx.Error(w, 500, "cannot create activity")
		return
	}
	s.publishConversationEvent(r.Context(), s.memberIDs(r.Context(), id), realtimeEvent{Type: "group.activity", ConversationID: id})
	s.notifyGroupActivity(r.Context(), recipients, id, activityID)
	httpx.JSON(w, 201, map[string]any{"activityId": activityID})
}

// Activity pins follow the group's pin permission. The activity content stays immutable.
func (s *server) setGroupActivityPin(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	conversationID, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	activityID, ok := parseID(w, r.PathValue("activityId"))
	if !ok {
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 500, "cannot change activity pin")
		return
	}
	defer tx.Rollback(r.Context())
	role, cfg, err := groupGovernanceTx(r.Context(), tx, conversationID, claims.UserID, true)
	if err != nil || !groupPermission(role, cfg, "pin") {
		httpx.Error(w, 403, "group pin permission required")
		return
	}
	var previous *time.Time
	err = tx.QueryRow(r.Context(), `SELECT a.pinned_at FROM group_activities a
        WHERE a.id=$1 AND a.conversation_id=$2 AND a.reminder_cancelled_at IS NULL
          AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE
            (b.blocker_id=$3 AND b.blocked_id=a.creator_id) OR
            (b.blocked_id=$3 AND b.blocker_id=a.creator_id))
        FOR UPDATE`, activityID, conversationID, claims.UserID).Scan(&previous)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "activity not found")
		return
	}
	if err != nil {
		httpx.Error(w, 500, "cannot check activity pin")
		return
	}
	pin := r.Method == http.MethodPut
	changed := (previous == nil) == pin
	if changed {
		_, err = tx.Exec(r.Context(), `UPDATE group_activities
            SET pinned_at=CASE WHEN $2::boolean THEN NOW() ELSE NULL END,
                pinned_by=CASE WHEN $2::boolean THEN $3::bigint ELSE NULL END
            WHERE id=$1`, activityID, pin, claims.UserID)
		if err != nil {
			httpx.Error(w, 500, "cannot change activity pin")
			return
		}
	}
	if err = tx.Commit(r.Context()); err != nil {
		httpx.Error(w, 500, "cannot change activity pin")
		return
	}
	if changed {
		s.publishConversationEvent(r.Context(), s.memberIDs(r.Context(), conversationID),
			realtimeEvent{Type: "group.activity", ConversationID: conversationID})
	}
	httpx.JSON(w, 200, map[string]any{"activityId": activityID, "pinned": pin, "changed": changed})
}

func (s *server) voteGroupActivity(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	conversationID, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	activityID, ok := parseID(w, r.PathValue("activityId"))
	if !ok {
		return
	}
	var body struct {
		OptionIndex   *int  `json:"optionIndex"`
		OptionIndices []int `json:"optionIndices"`
	}
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, 1024)).Decode(&body) != nil || (body.OptionIndex == nil && len(body.OptionIndices) == 0) || (body.OptionIndex != nil && body.OptionIndices != nil) {
		httpx.Error(w, 400, "invalid vote")
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 500, "cannot vote")
		return
	}
	defer tx.Rollback(r.Context())
	if err := groupActivityMemberTx(r.Context(), tx, conversationID, claims.UserID); err != nil {
		httpx.Error(w, 403, "not a group member")
		return
	}
	var kind string
	var total int
	var multiple, anonymous, closed bool
	var closesAt *time.Time
	err = tx.QueryRow(r.Context(), `SELECT kind,jsonb_array_length(options),poll_multiple_choice,poll_anonymous,
        poll_closed_at IS NOT NULL,poll_closes_at
        FROM group_activities a WHERE a.id=$1 AND a.conversation_id=$2 AND a.reminder_cancelled_at IS NULL
        AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE
          (b.blocker_id=$3 AND b.blocked_id=a.creator_id) OR (b.blocked_id=$3 AND b.blocker_id=a.creator_id))
        FOR UPDATE`, activityID, conversationID, claims.UserID).Scan(&kind, &total, &multiple, &anonymous, &closed, &closesAt)
	if errors.Is(err, pgx.ErrNoRows) || (err == nil && kind != "poll") {
		httpx.Error(w, 404, "poll not found")
		return
	}
	if err != nil {
		httpx.Error(w, 500, "cannot vote")
		return
	}
	if closed || (closesAt != nil && !closesAt.After(time.Now())) {
		httpx.Error(w, 409, "poll closed")
		return
	}
	selected := body.OptionIndices
	if body.OptionIndex != nil {
		selected = []int{*body.OptionIndex}
	}
	if len(selected) == 0 || len(selected) > total || (!multiple && len(selected) != 1) {
		httpx.Error(w, 400, "invalid poll option")
		return
	}
	slices.Sort(selected)
	for i, index := range selected {
		if index < 0 || index >= total || (i > 0 && selected[i-1] == index) {
			httpx.Error(w, 400, "invalid poll option")
			return
		}
	}
	var previous []int
	previousErr := tx.QueryRow(r.Context(), `SELECT COALESCE(option_indices,ARRAY[option_index::integer]) FROM group_activity_votes
 WHERE activity_id=$1 AND user_id=$2`, activityID, claims.UserID).Scan(&previous)
	if previousErr != nil && !errors.Is(previousErr, pgx.ErrNoRows) {
		httpx.Error(w, 500, "cannot vote")
		return
	}
	if previousErr == nil && slices.Equal(previous, selected) {
		httpx.JSON(w, 200, map[string]any{"changed": false})
		return
	}
	_, err = tx.Exec(r.Context(), `INSERT INTO group_activity_votes(activity_id,user_id,option_index,option_indices)
 VALUES($1,$2,$3,$4) ON CONFLICT(activity_id,user_id) DO UPDATE SET option_index=EXCLUDED.option_index,
 option_indices=EXCLUDED.option_indices,updated_at=NOW()`, activityID, claims.UserID, selected[0], selected)
	eventKind := "voted"
	if previousErr == nil {
		eventKind = "vote_changed"
	}
	if err == nil && !anonymous {
		_, err = tx.Exec(r.Context(), `INSERT INTO group_activity_events(conversation_id,activity_id,actor_id,kind)
   VALUES($1,$2,$3,$4)`, conversationID, activityID, claims.UserID, eventKind)
	}
	var recipients []int64
	if err == nil && previousErr != nil && !anonymous {
		recipients, err = insertGroupActivityNotifications(r.Context(), tx, conversationID, activityID, claims.UserID, "group_vote")
	}
	if err == nil {
		err = tx.Commit(r.Context())
	}
	if err != nil {
		log.Printf("vote group activity failed: %v", err)
		httpx.Error(w, 500, "cannot vote")
		return
	}
	s.publishConversationEvent(r.Context(), s.memberIDs(r.Context(), conversationID), realtimeEvent{Type: "group.activity", ConversationID: conversationID})
	s.notifyGroupActivity(r.Context(), recipients, conversationID, activityID)
	httpx.JSON(w, 200, map[string]any{"changed": true})
}

// Persist notifications only for current, unblocked group members. A vote alerts the activity creator once per voter.
func insertGroupActivityNotifications(ctx context.Context, tx pgx.Tx, conversationID, activityID, actorID int64, kind string) ([]int64, error) {
	rows, err := tx.Query(ctx, `INSERT INTO activity_notifications(user_id,actor_id,kind,conversation_id,activity_id,event_id)
  SELECT cm.user_id,$3::bigint,$4::text,$1::bigint,$2::bigint,$2::bigint FROM conversation_members cm
  JOIN group_activities a ON a.id=$2 AND a.conversation_id=cm.conversation_id
  WHERE cm.conversation_id=$1 AND cm.user_id<>$3
    AND ($4='group_activity' OR cm.user_id=a.creator_id)
    AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=cm.user_id AND b.blocked_id=$3) OR (b.blocker_id=$3 AND b.blocked_id=cm.user_id)
      OR (b.blocker_id=cm.user_id AND b.blocked_id=a.creator_id) OR (b.blocker_id=a.creator_id AND b.blocked_id=cm.user_id))
  ON CONFLICT(user_id,actor_id,kind,event_id) DO NOTHING RETURNING user_id`, conversationID, activityID, actorID, kind)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var ids []int64
	for rows.Next() {
		var id int64
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		ids = append(ids, id)
	}
	return ids, rows.Err()
}

func (s *server) notifyGroupActivity(ctx context.Context, recipients []int64, conversationID, activityID int64) {
	if len(recipients) == 0 {
		return
	}
	s.publishConversationEvent(ctx, recipients, realtimeEvent{Type: "feed.notification.updated"})
	if s.push == nil || !s.push.Configured() {
		return
	}
	rows, err := s.db.Query(ctx, `SELECT cm.user_id FROM conversation_members cm LEFT JOIN group_notification_preferences p ON p.conversation_id=cm.conversation_id AND p.user_id=cm.user_id
  WHERE cm.conversation_id=$1 AND cm.user_id=ANY($2::bigint[]) AND COALESCE(p.message_notifications,TRUE) AND NOT COALESCE(p.muted_until>NOW(),FALSE)`, conversationID, recipients)
	if err != nil {
		return
	}
	defer rows.Close()
	var ids []int64
	for rows.Next() {
		var id int64
		if rows.Scan(&id) == nil {
			ids = append(ids, id)
		}
	}
	if rows.Err() != nil {
		return
	}
	s.sendPushAsync(ids, onesignalx.Notification{Title: "ChatNet", MessageKey: "group.activity", URL: fmt.Sprintf("https://chat.codelocal.cloud/?tab=chat&conversation=%d", conversationID), Data: map[string]any{"type": "group.activity", "conversationId": conversationID, "activityId": activityID}})
}
