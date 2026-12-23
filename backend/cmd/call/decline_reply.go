package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"time"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

func (s *server) declineCall(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	callID := strings.TrimSpace(r.PathValue("id"))
	if !validOpaqueID(callID, "call_") {
		httpx.Error(w, 403, "not allowed to access this call")
		return
	}
	var body struct {
		Message *string `json:"message"`
	}
	if r.Body != nil {
		decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 8192))
		if err := decoder.Decode(&body); err != io.EOF {
			if err != nil || decoder.Decode(new(any)) != io.EOF {
				httpx.Error(w, 400, "invalid decline request")
				return
			}
		}
	}
	text := ""
	if body.Message != nil {
		if utf8.RuneCountInString(*body.Message) > 200 {
			httpx.Error(w, 400, "message must be <= 200 characters")
			return
		}
		text = strings.TrimSpace(*body.Message)
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 503, "cannot decline call")
		return
	}
	defer tx.Rollback(r.Context())
	if _, err = tx.Exec(r.Context(), "SELECT pg_advisory_xact_lock(hashtextextended($1,0))", callID); err != nil {
		httpx.Error(w, 503, "cannot decline call")
		return
	}
	var call callSession
	var kind string
	var declinedAt, leftAt *time.Time
	// Declining a call is safe even if the other participant just blocked
	// contact. Only the invited member's state can be changed. Sending the
	// optional message is separately authorized by the ordinary chat route.
	err = tx.QueryRow(r.Context(), `SELECT cs.id,cs.conversation_id,cs.created_by,cs.media_type,cs.status,cs.livekit_room,
        cs.created_at,cs.started_at,cs.ended_at,c.type,p.declined_at,p.left_at
        FROM call_sessions cs JOIN conversations c ON c.id=cs.conversation_id
        JOIN conversation_members cm ON cm.conversation_id=c.id AND cm.user_id=$2
        JOIN call_participants p ON p.call_id=cs.id AND p.user_id=$2
        WHERE cs.id=$1 FOR UPDATE OF cs,p FOR KEY SHARE OF cm`, callID, claims.UserID).Scan(&call.ID, &call.ConversationID, &call.CreatedBy, &call.MediaType, &call.Status, &call.RoomName, &call.CreatedAt, &call.StartedAt, &call.EndedAt, &kind, &declinedAt, &leftAt)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 403, "not allowed to access this call")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot verify call invitation")
		return
	}
	changed, finished := false, false
	if declinedAt == nil && leftAt == nil && (call.Status == "ringing" || call.Status == "active") {
		var now time.Time
		err = tx.QueryRow(r.Context(), `UPDATE call_participants SET declined_at=NOW(),left_at=NOW()
            WHERE call_id=$1 AND user_id=$2 RETURNING declined_at`, call.ID, claims.UserID).Scan(&now)
		if err != nil {
			httpx.Error(w, 503, "cannot decline call")
			return
		}
		declinedAt = &now
		changed = true
		if kind == "direct" || claims.UserID == call.CreatedBy {
			err = tx.QueryRow(r.Context(), "UPDATE call_sessions SET status='cancelled',ended_at=NOW() WHERE id=$1 RETURNING ended_at", call.ID).Scan(&call.EndedAt)
			if err != nil {
				httpx.Error(w, 503, "cannot cancel call")
				return
			}
			if _, err = tx.Exec(r.Context(), "UPDATE call_participants SET left_at=COALESCE(left_at,NOW()) WHERE call_id=$1", call.ID); err != nil {
				httpx.Error(w, 503, "cannot cancel call")
				return
			}
			if _, err = tx.Exec(r.Context(), `INSERT INTO call_revocations(reason,conversation_id,call_id,actor_user_id,target_user_id)
                VALUES('call_finished',$1,$2,$3,$3) ON CONFLICT DO NOTHING`, call.ConversationID, call.ID, call.CreatedBy); err != nil {
				httpx.Error(w, 503, "cannot cancel call")
				return
			}
			call.Status = "cancelled"
			finished = true
		} else {
			if _, err = tx.Exec(r.Context(), `INSERT INTO call_revocations(reason,conversation_id,call_id,actor_user_id,target_user_id)
                VALUES('participant_left',$1,$2,$3,$3) ON CONFLICT DO NOTHING`, call.ConversationID, call.ID, claims.UserID); err != nil {
				httpx.Error(w, 503, "cannot decline call")
				return
			}
		}
	}
	if err = tx.Commit(r.Context()); err != nil {
		httpx.Error(w, 503, "cannot decline call")
		return
	}
	if changed {
		if finished {
			s.afterCallFinished(r.Context(), call)
		} else {
			s.publishCallEvent(r.Context(), s.callUserIDs(r.Context(), call.ID), "call.updated", call)
		}
	}
	if text == "" {
		httpx.JSON(w, 200, call)
		return
	}
	result := "not_declined"
	if declinedAt != nil {
		allowed, _, e := s.limiter.Allow(r.Context(), "call-decline-message", fmt.Sprintf("u:%d", claims.UserID), 10, time.Minute)
		if e != nil {
			result = "unavailable"
		} else if !allowed {
			result = "rate_limited"
		} else {
			result = s.sendDeclineReply(r, call, claims.UserID, text)
		}
	}
	// An uncertain upstream response is not proof that a message was lost.
	// Retrying with the same text reuses the same chat idempotency key.
	httpx.JSON(w, 200, struct {
		callSession
		MessageSent   bool   `json:"messageSent"`
		MessageStatus string `json:"messageStatus"`
	}{call, result == "sent", result})
}

func declineReplyClientID(callID string, userID int64) string {
	hash := sha256.Sum256([]byte(fmt.Sprintf("%s:%d", callID, userID)))
	return "call-decline-" + hex.EncodeToString(hash[:24])
}

func (s *server) sendDeclineReply(r *http.Request, call callSession, userID int64, text string) string {
	endpoint, err := url.Parse(s.chatURL)
	if err != nil || endpoint.Host == "" || endpoint.User != nil || endpoint.RawQuery != "" || endpoint.Fragment != "" || (endpoint.Scheme != "http" && endpoint.Scheme != "https") {
		return "unavailable"
	}
	token := authx.TokenFromRequest(r)
	if token == "" {
		return "not_sent"
	}
	payload, err := json.Marshal(map[string]string{"text": text, "clientId": declineReplyClientID(call.ID, userID)})
	if err != nil {
		return "not_sent"
	}
	endpoint.Path = strings.TrimRight(endpoint.Path, "/") + fmt.Sprintf("/api/conversations/%d/messages", call.ConversationID)
	req, err := http.NewRequestWithContext(r.Context(), http.MethodPost, endpoint.String(), bytes.NewReader(payload))
	if err != nil {
		return "unavailable"
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+token)
	client := http.Client{Timeout: 5 * time.Second, CheckRedirect: func(_ *http.Request, _ []*http.Request) error { return http.ErrUseLastResponse }}
	resp, err := client.Do(req)
	if err != nil {
		return "unconfirmed"
	}
	defer resp.Body.Close()
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 8192))
	switch {
	case resp.StatusCode >= 200 && resp.StatusCode < 300:
		return "sent"
	case resp.StatusCode >= 400 && resp.StatusCode < 500:
		return "not_sent"
	case resp.StatusCode >= 500:
		return "unconfirmed"
	default:
		return "unavailable"
	}
}
