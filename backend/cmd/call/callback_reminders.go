package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net/http"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/onesignalx"
	"github.com/jackc/pgx/v5"
)

const callbackEligibleSQL = `SELECT EXISTS(
    SELECT 1 FROM call_sessions c
    JOIN call_participants p ON p.call_id=c.id AND p.user_id=$2
    JOIN conversation_members me ON me.conversation_id=c.conversation_id AND me.user_id=$2
    JOIN conversation_members peer ON peer.conversation_id=c.conversation_id AND peer.user_id=c.created_by
    WHERE c.id=$1 AND c.created_by<>$2
      AND (p.declined_at IS NOT NULL OR (p.joined_at IS NULL AND c.status IN ('ended','cancelled')))
      AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
          (b.blocker_id=$2 AND b.blocked_id=c.created_by) OR (b.blocked_id=$2 AND b.blocker_id=c.created_by))
      AND NOT EXISTS(SELECT 1 FROM call_sessions next_call
          WHERE next_call.conversation_id=c.conversation_id AND next_call.created_by=$2
            AND next_call.created_at>c.created_at)
)`

func (s *server) putCallbackReminder(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id := strings.TrimSpace(r.PathValue("id"))
	if !validOpaqueID(id, "call_") {
		httpx.Error(w, 404, "call not found")
		return
	}
	minutes := 15
	var body struct {
		Minutes *int `json:"minutes"`
	}
	if r.Body != nil {
		d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096))
		d.DisallowUnknownFields()
		if err := d.Decode(&body); err != io.EOF {
			if err != nil || d.Decode(new(any)) != io.EOF {
				httpx.Error(w, 400, "invalid reminder request")
				return
			}
		}
	}
	if body.Minutes != nil {
		minutes = *body.Minutes
	}
	if minutes < 1 || minutes > 1440 {
		httpx.Error(w, 400, "minutes must be 1 to 1440")
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 503, "cannot schedule reminder")
		return
	}
	defer tx.Rollback(r.Context())
	var eligible bool
	if err = tx.QueryRow(r.Context(), callbackEligibleSQL, id, claims.UserID).Scan(&eligible); err != nil {
		httpx.Error(w, 503, "cannot verify callback")
		return
	}
	if !eligible {
		httpx.Error(w, 409, "callback reminder unavailable")
		return
	}
	var due time.Time
	err = tx.QueryRow(r.Context(), `INSERT INTO call_callback_reminders(call_id,user_id,due_at)
        VALUES($1,$2,NOW()+make_interval(mins=>$3))
        ON CONFLICT(call_id,user_id) DO UPDATE SET due_at=EXCLUDED.due_at,updated_at=NOW(),notified_at=NULL,cancelled_at=NULL
        RETURNING due_at`, id, claims.UserID, minutes).Scan(&due)
	if err != nil || tx.Commit(r.Context()) != nil {
		httpx.Error(w, 503, "cannot schedule reminder")
		return
	}
	httpx.JSON(w, 200, map[string]any{"callId": id, "dueAt": due})
}

func (s *server) deleteCallbackReminder(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id := strings.TrimSpace(r.PathValue("id"))
	if !validOpaqueID(id, "call_") {
		httpx.Error(w, 404, "call not found")
		return
	}
	tag, err := s.db.Exec(r.Context(), `UPDATE call_callback_reminders SET cancelled_at=COALESCE(cancelled_at,NOW()),updated_at=NOW()
        WHERE call_id=$1 AND user_id=$2 AND notified_at IS NULL`, id, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "cannot cancel reminder")
		return
	}
	if tag.RowsAffected() == 0 {
		var alreadyNotified bool
		if err = s.db.QueryRow(r.Context(), "SELECT EXISTS(SELECT 1 FROM call_callback_reminders WHERE call_id=$1 AND user_id=$2 AND notified_at IS NOT NULL)", id, claims.UserID).Scan(&alreadyNotified); err != nil {
			httpx.Error(w, 503, "cannot verify reminder")
			return
		}
		if alreadyNotified {
			httpx.Error(w, 409, "reminder already notified")
			return
		}
	}
	httpx.JSON(w, 200, map[string]any{"callId": id, "cancelled": true})
}

func (s *server) runCallbackReminders(ctx context.Context) {
	ticker := time.NewTicker(2 * time.Second)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			for range 32 {
				jobCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
				processed, err := s.processCallbackReminder(jobCtx)
				cancel()
				if err != nil {
					log.Printf("callback reminder worker failed: %T", err)
					break
				}
				if !processed {
					break
				}
			}
		}
	}
}

// Claim and commit a marker before publishing, like group reminders. Two
// workers cannot publish one scheduled instance; a failed transaction leaves
// it pending. Transport remains best-effort after the marker commits.
func (s *server) processCallbackReminder(ctx context.Context) (bool, error) {
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return false, err
	}
	defer tx.Rollback(ctx)
	var callID string
	var user, room int64
	err = tx.QueryRow(ctx, `SELECT r.call_id,r.user_id,c.conversation_id FROM call_callback_reminders r JOIN call_sessions c ON c.id=r.call_id
        WHERE r.notified_at IS NULL AND r.cancelled_at IS NULL AND r.due_at<=NOW()
        ORDER BY r.due_at,r.call_id,r.user_id LIMIT 1 FOR UPDATE OF r SKIP LOCKED`).Scan(&callID, &user, &room)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	var eligible bool
	if err = tx.QueryRow(ctx, callbackEligibleSQL, callID, user).Scan(&eligible); err != nil {
		return false, err
	}
	if eligible {
		_, err = tx.Exec(ctx, "UPDATE call_callback_reminders SET notified_at=NOW() WHERE call_id=$1 AND user_id=$2", callID, user)
	} else {
		_, err = tx.Exec(ctx, "UPDATE call_callback_reminders SET cancelled_at=NOW() WHERE call_id=$1 AND user_id=$2", callID, user)
	}
	if err != nil {
		return false, err
	}
	if err = tx.Commit(ctx); err != nil {
		return false, err
	}
	if !eligible {
		return true, nil
	}
	// A callback or membership change committed while the job ran suppresses
	// the event too. Do not expose caller identity or any data to others.
	if err = s.db.QueryRow(ctx, callbackEligibleSQL, callID, user).Scan(&eligible); err != nil {
		return true, err
	}
	if !eligible {
		return true, nil
	}
	s.publishRawEvent(ctx, []int64{user}, callEvent{Type: "call.reminder", CallID: callID, ConversationID: room})
	s.sendPushAsync([]int64{user}, onesignalx.Notification{Title: "ChatNet", MessageKey: "call.reminder", URL: fmt.Sprintf("%s/?conversation=%d", s.webURL, room), Data: map[string]any{"type": "call.reminder", "callId": callID, "conversationId": room}})
	return true, nil
}
