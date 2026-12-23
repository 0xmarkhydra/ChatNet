package main

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/mailer"
	"github.com/jackc/pgx/v5"
	"golang.org/x/crypto/bcrypt"
)

// Draft only: do not register until AGENT-64 retention and cross-service
// visibility rules are approved and all login/chat/call paths enforce them.
// No destructive worker is wired or implemented by this preparation.
func (s *server) registerAccountDeletion(mux *http.ServeMux) {
	mux.Handle("POST /api/auth/account-deletion", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.requestAccountDeletion)))
	mux.HandleFunc("POST /api/auth/account-deletion/cancel", s.cancelAccountDeletion)
}

type deletionProof struct {
	Password      string `json:"password"`
	TwoFactorCode string `json:"twoFactorCode"`
}

func (s *server) verifyDeletionProof(w http.ResponseWriter, r *http.Request, tx pgx.Tx, u user, hash string, proof deletionProof) bool {
	if len(proof.Password) < 1 || len(proof.Password) > 72 || !hasPassword(hash) || bcrypt.CompareHashAndPassword([]byte(hash), []byte(proof.Password)) != nil {
		httpx.Error(w, 401, "incorrect verification")
		return false
	}
	f, err := readTwoFactor(r.Context(), tx, u.ID)
	if err != nil {
		httpx.Error(w, 503, "cannot verify account")
		return false
	}
	if f.enabled {
		if !s.allow(w, r, "2fa-account", strconv.FormatInt(u.ID, 10), 10, 10*time.Minute) {
			return false
		}
		if err = s.consumeTwoFactorCode(r.Context(), tx, u.ID, f, strings.TrimSpace(proof.TwoFactorCode)); err != nil {
			twoFactorCodeError(w, err)
			return false
		}
	}
	return true
}

func (s *server) requestAccountDeletion(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	var in deletionProof
	if !decodeAuthBody(w, r, &in) {
		return
	}
	if !s.allow(w, r, "delete-account", strconv.FormatInt(claims.UserID, 10), 10, 10*time.Minute) || !s.allow(w, r, "delete-account-ip", clientIP(r, s.trustedProxies), 40, 10*time.Minute) {
		return
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "cannot request deletion")
		return
	}
	defer tx.Rollback(ctx)
	u, hash, err := lockTwoFactorUser(ctx, tx, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "cannot request deletion")
		return
	}
	active, err := authx.SessionActive(ctx, tx, claims)
	if err != nil {
		httpx.Error(w, 503, "cannot verify session")
		return
	}
	if !active {
		httpx.Error(w, 401, "session expired")
		return
	}
	if !s.verifyDeletionProof(w, r, tx, u, hash, in) {
		return
	}
	var owner bool
	if err = tx.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM conversation_members cm JOIN conversations c ON c.id=cm.conversation_id WHERE cm.user_id=$1 AND cm.role='owner' AND c.type='group' AND c.saved_owner_id IS NULL)`, u.ID).Scan(&owner); err != nil {
		httpx.Error(w, 503, "cannot check group ownership")
		return
	}
	if owner {
		httpx.Error(w, 409, "transfer group ownership before account deletion")
		return
	}
	var id int64
	var deadline time.Time
	err = tx.QueryRow(ctx, `INSERT INTO account_deletion_requests(user_id) VALUES($1) ON CONFLICT(user_id) WHERE cancelled_at IS NULL DO NOTHING RETURNING id,delete_after`, u.ID).Scan(&id, &deadline)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 409, "account deletion already pending")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot request deletion")
		return
	}
	if _, err = tx.Exec(ctx, "DELETE FROM two_factor_login_tickets WHERE user_id=$1", u.ID); err != nil {
		httpx.Error(w, 503, "cannot revoke login tickets")
		return
	}
	rows, err := tx.Query(ctx, "DELETE FROM auth_sessions WHERE user_id=$1 RETURNING session_id::text", u.ID)
	if err != nil {
		httpx.Error(w, 503, "cannot revoke sessions")
		return
	}
	sessions := []string{}
	for rows.Next() {
		var sid string
		if err = rows.Scan(&sid); err != nil {
			rows.Close()
			httpx.Error(w, 503, "cannot revoke sessions")
			return
		}
		sessions = append(sessions, sid)
	}
	err = rows.Err()
	rows.Close()
	if err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "cannot request deletion")
		return
	}
	after, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	s.notifySessionRevoked(after, u.ID, sessions...)
	cancel()
	// A notification failure must not claim the email was sent, or roll back the
	// persisted grace period after sessions are revoked.
	emailStatus := "pending"
	if client, err := mailer.New(s.resendKey, s.emailFrom, s.resendBase); err == nil {
		after, cancel = context.WithTimeout(context.Background(), 8*time.Second)
		if s.notifyDeletionRequest(after, client, id) == nil {
			emailStatus = "sent"
		}
		cancel()
	}
	httpx.JSON(w, 202, map[string]any{"id": id, "status": "pending", "deleteAfter": deadline, "emailStatus": emailStatus})
}

func (s *server) cancelAccountDeletion(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	ctx := r.Context()
	var in struct {
		Identifier string `json:"identifier"`
		deletionProof
	}
	if !decodeAuthBody(w, r, &in) {
		return
	}
	identifier := strings.ToLower(strings.TrimSpace(in.Identifier))
	if len(identifier) < 3 || len(identifier) > 254 || len(in.Password) < 1 || len(in.Password) > 72 {
		httpx.Error(w, 401, "incorrect verification")
		return
	}
	if !s.allow(w, r, "cancel-deletion-ip", clientIP(r, s.trustedProxies), 40, 10*time.Minute) || !s.allow(w, r, "cancel-deletion-identifier", identifier, 10, 10*time.Minute) {
		return
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "cannot cancel deletion")
		return
	}
	defer tx.Rollback(ctx)
	var id int64
	if strings.Contains(identifier, "@") {
		err = tx.QueryRow(ctx, "SELECT id FROM users WHERE email=$1", identifier).Scan(&id)
	} else {
		err = tx.QueryRow(ctx, "SELECT min(id) FROM users WHERE lower(username)=$1 HAVING count(*)=1", identifier).Scan(&id)
	}
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 401, "incorrect verification")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot verify account")
		return
	}
	u, hash, err := lockTwoFactorUser(ctx, tx, id)
	if err != nil {
		httpx.Error(w, 503, "cannot verify account")
		return
	}
	// Verify identifier again under the same lock (it may have changed).
	if strings.ToLower(u.Email) != identifier && strings.ToLower(u.Username) != identifier {
		httpx.Error(w, 401, "incorrect verification")
		return
	}
	if !s.verifyDeletionProof(w, r, tx, u, hash, in.deletionProof) {
		return
	}
	var cancelled int64
	err = tx.QueryRow(ctx, `UPDATE account_deletion_requests SET cancelled_at=NOW() WHERE user_id=$1 AND cancelled_at IS NULL AND delete_after>NOW() RETURNING id`, id).Scan(&cancelled)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 409, "no cancellable deletion request")
		return
	}
	if err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "cannot cancel deletion")
		return
	}
	// Explicit cancellation does not silently issue/reinstate any session.
	httpx.JSON(w, 200, map[string]any{"id": cancelled, "status": "cancelled"})
}

func (s *server) pendingAccountDeletion(ctx context.Context, userID int64) (*time.Time, error) {
	var deadline time.Time
	err := s.db.QueryRow(ctx, "SELECT delete_after FROM account_deletion_requests WHERE user_id=$1 AND cancelled_at IS NULL", userID).Scan(&deadline)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	return &deadline, nil
}

func (s *server) notifyDeletionRequest(ctx context.Context, client *mailer.Client, id int64) error {
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)
	var email string
	var deadline time.Time
	err = tx.QueryRow(ctx, `SELECT u.email,d.delete_after FROM account_deletion_requests d JOIN users u ON u.id=d.user_id WHERE d.id=$1 AND d.cancelled_at IS NULL AND d.notice_sent_at IS NULL FOR UPDATE OF d`, id).Scan(&email, &deadline)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil
	}
	if err != nil {
		return err
	}
	body := "Your ChatNet account deletion was requested. Scheduled for " + deadline.UTC().Format(time.RFC3339) + ". You can cancel before that time."
	if err = client.Send(ctx, mailer.Message{To: email, Subject: "ChatNet account deletion requested", Text: body}, fmt.Sprintf("account-deletion-%d", id)); err != nil {
		return err
	}
	if _, err = tx.Exec(ctx, "UPDATE account_deletion_requests SET notice_sent_at=NOW() WHERE id=$1", id); err != nil {
		return err
	}
	return tx.Commit(ctx)
}

// A schema inventory, not authorization to delete objects. Retention decisions
// are recorded separately from FK actions; do not infer deletion rules from ON DELETE.
const accountDeletionFKQuery = `SELECT c.conrelid::regclass::text||'.'||a.attname::text,c.confdeltype::text
 FROM pg_constraint c CROSS JOIN LATERAL unnest(c.conkey) col(attnum)
 JOIN pg_attribute a ON a.attrelid=c.conrelid AND a.attnum=col.attnum
 WHERE c.contype='f' AND c.confrelid='users'::regclass ORDER BY 1`
