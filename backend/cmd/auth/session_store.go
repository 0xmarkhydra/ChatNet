package main

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

// accountStore reads accounts for password login and the /me endpoint.
type accountStore interface {
	passwordAccount(ctx context.Context, email string) (u user, passwordHash string, err error)
	// passwordAccountByUsername matches case-insensitively and refuses names
	// that more than one legacy account shares.
	passwordAccountByUsername(ctx context.Context, username string) (u user, passwordHash string, err error)
	usernameExists(ctx context.Context, username string) (bool, error)
	userByID(ctx context.Context, id int64) (user, error)
	taken(ctx context.Context, email, username string) (bool, error)
	// createVerified inserts an account whose email was just verified. For an
	// email-only sign-in an existing account is reused and marked verified.
	createVerified(ctx context.Context, email, username, passwordHash, displayName string, emailOnly bool) (user, error)
}

// sessionStore owns the auth_sessions table. Every lookup takes the hashed
// refresh token; raw tokens never reach the database. Not-found results are
// returned as pgx.ErrNoRows so handlers can tell them from outages.
type sessionStore interface {
	create(ctx context.Context, userID int64, tokenHash string, expires time.Time, userAgent string) (sessionID string, err error)
	refresh(ctx context.Context, tokenHash string) (u user, sessionID string, err error)
	revokeByToken(ctx context.Context, tokenHash string) (userID int64, sessionID string, err error)
	owner(ctx context.Context, tokenHash string) (userID int64, sessionID string, err error)
	listActive(ctx context.Context, userID int64) ([]managedSession, error)
	// revokeOwned and revokeOthers record "other_session_revoked" in the
	// account's security history in the same transaction.
	revokeOwned(ctx context.Context, tokenHash, sessionID string, audit qrDevice) (userID int64, revokedID string, err error)
	revokeOthers(ctx context.Context, userID int64, tokenHash string, audit qrDevice) ([]string, error)
}

// authDB is satisfied by both the pool and a transaction, so a session can be
// created inside the transaction that checked the password and second factor.
type authDB interface {
	Begin(ctx context.Context) (pgx.Tx, error)
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
	Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error)
}

type postgresAuthStore struct{ db authDB }

func (s *server) accounts() accountStore { return postgresAuthStore{db: s.db} }
func (s *server) sessions() sessionStore { return postgresAuthStore{db: s.db} }

func (p postgresAuthStore) passwordAccount(ctx context.Context, email string) (user, string, error) {
	var u user
	var hash string
	err := p.db.QueryRow(ctx, `
		SELECT id,email,username,display_name,password_hash,created_at
		FROM users WHERE email=$1`, email,
	).Scan(&u.ID, &u.Email, &u.Username, &u.DisplayName, &hash, &u.CreatedAt)
	return u, hash, err
}

func (p postgresAuthStore) passwordAccountByUsername(ctx context.Context, username string) (user, string, error) {
	var u user
	var hash string
	err := p.db.QueryRow(ctx, `
		SELECT id,email,username,display_name,password_hash,created_at
		FROM users
		WHERE lower(username)=$1 AND (SELECT count(*) FROM users WHERE lower(username)=$1)=1`, username,
	).Scan(&u.ID, &u.Email, &u.Username, &u.DisplayName, &hash, &u.CreatedAt)
	return u, hash, err
}

func (p postgresAuthStore) usernameExists(ctx context.Context, username string) (bool, error) {
	var exists bool
	err := p.db.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM users WHERE lower(username)=$1)`, username).Scan(&exists)
	return exists, err
}

func (p postgresAuthStore) userByID(ctx context.Context, id int64) (user, error) {
	var u user
	err := p.db.QueryRow(ctx, `
		SELECT id,email,username,display_name,created_at FROM users WHERE id=$1`, id,
	).Scan(&u.ID, &u.Email, &u.Username, &u.DisplayName, &u.CreatedAt)
	return u, err
}

func (p postgresAuthStore) taken(ctx context.Context, email, username string) (bool, error) {
	var exists bool
	err := p.db.QueryRow(ctx, `
		SELECT EXISTS(SELECT 1 FROM users WHERE email=$1 OR username=$2)`, email, username,
	).Scan(&exists)
	return exists, err
}

func (p postgresAuthStore) createVerified(ctx context.Context, email, username, passwordHash, displayName string, emailOnly bool) (user, error) {
	query := `
		INSERT INTO users(email,username,password_hash,display_name,email_verified_at)
		VALUES($1,$2,$3,$4,NOW())`
	if emailOnly {
		query += ` ON CONFLICT (email) DO UPDATE SET email_verified_at=NOW()`
	}
	query += ` RETURNING id,email,username,display_name,created_at`
	var u user
	err := p.db.QueryRow(ctx, query, email, username, passwordHash, displayName).
		Scan(&u.ID, &u.Email, &u.Username, &u.DisplayName, &u.CreatedAt)
	return u, err
}

func (p postgresAuthStore) create(ctx context.Context, userID int64, tokenHash string, expires time.Time, userAgent string) (string, error) {
	// Delete expired credentials without extending the lifetime of active ones.
	var sessionID string
	err := p.db.QueryRow(ctx, `
		WITH expired AS (DELETE FROM auth_sessions WHERE expires_at <= NOW())
		INSERT INTO auth_sessions(token_hash,user_id,expires_at,user_agent)
		VALUES($1,$2,$3,LEFT($4,180))
		RETURNING session_id::text`,
		tokenHash, userID, expires, userAgent).Scan(&sessionID)
	return sessionID, err
}

func (p postgresAuthStore) refresh(ctx context.Context, tokenHash string) (user, string, error) {
	// Fixed-expiry refresh tokens support concurrent tabs/retries. Each valid
	// refresh updates the last-seen timestamp without prolonging its 90-day TTL.
	var u user
	var sessionID string
	err := p.db.QueryRow(ctx, `
		WITH current_session AS (
			UPDATE auth_sessions
			SET last_seen_at=NOW()
			WHERE token_hash=$1 AND expires_at>NOW()
			RETURNING user_id,session_id
		)
		SELECT u.id,u.email,u.username,u.display_name,u.created_at,s.session_id::text
		FROM current_session s JOIN users u ON u.id=s.user_id
	`, tokenHash).Scan(&u.ID, &u.Email, &u.Username, &u.DisplayName, &u.CreatedAt, &sessionID)
	return u, sessionID, err
}

func (p postgresAuthStore) revokeByToken(ctx context.Context, tokenHash string) (int64, string, error) {
	var userID int64
	var sessionID string
	err := p.db.QueryRow(ctx, "DELETE FROM auth_sessions WHERE token_hash=$1 RETURNING user_id,session_id::text", tokenHash).
		Scan(&userID, &sessionID)
	return userID, sessionID, err
}

// The valid refresh credential is the authority for session administration.
// Never trust a caller-supplied userId, and never expose refresh-token hashes.
func (p postgresAuthStore) owner(ctx context.Context, tokenHash string) (int64, string, error) {
	var userID int64
	var currentID string
	err := p.db.QueryRow(ctx, `
		SELECT user_id,session_id::text
		FROM auth_sessions
		WHERE token_hash=$1 AND expires_at>NOW()
	`, tokenHash).Scan(&userID, &currentID)
	return userID, currentID, err
}

func (p postgresAuthStore) listActive(ctx context.Context, userID int64) ([]managedSession, error) {
	rows, err := p.db.Query(ctx, `
		SELECT session_id::text,user_agent,created_at,last_seen_at,expires_at
		FROM auth_sessions
		WHERE user_id=$1 AND expires_at>NOW()
		ORDER BY last_seen_at DESC,created_at DESC
		LIMIT 100
	`, userID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	items := []managedSession{}
	for rows.Next() {
		var item managedSession
		if err := rows.Scan(&item.ID, &item.UserAgent, &item.CreatedAt, &item.LastSeenAt, &item.ExpiresAt); err != nil {
			return nil, err
		}
		items = append(items, item)
	}
	return items, rows.Err()
}

func (p postgresAuthStore) revokeOwned(ctx context.Context, tokenHash, sessionID string, audit qrDevice) (int64, string, error) {
	tx, err := p.db.Begin(ctx)
	if err != nil {
		return 0, "", err
	}
	defer tx.Rollback(ctx)
	// Match password/2FA lock ordering: account first, sessions second.
	var ownerID int64
	if err = tx.QueryRow(ctx, "SELECT user_id FROM auth_sessions WHERE token_hash=$1 AND expires_at>NOW()", tokenHash).Scan(&ownerID); err != nil {
		return 0, "", err
	}
	if _, _, err = lockTwoFactorUser(ctx, tx, ownerID); err != nil {
		return 0, "", err
	}
	// One statement binds the target to the owner of the active refresh token.
	// A leaked session ID alone never grants permission to revoke another user.
	var userID int64
	var revokedID string
	var other bool
	err = tx.QueryRow(ctx, `
		DELETE FROM auth_sessions
		WHERE session_id=$2::uuid
		  AND user_id=(
		    SELECT user_id FROM auth_sessions
		    WHERE token_hash=$1 AND expires_at>NOW()
		  )
		RETURNING user_id,session_id::text,token_hash<>$1
	`, tokenHash, sessionID).Scan(&userID, &revokedID, &other)
	if err != nil {
		return 0, "", err
	}
	if other {
		if err = recordSecurityAction(ctx, tx, userID, "other_session_revoked", audit); err != nil {
			return 0, "", err
		}
	}
	return userID, revokedID, tx.Commit(ctx)
}

func (p postgresAuthStore) revokeOthers(ctx context.Context, userID int64, tokenHash string, audit qrDevice) ([]string, error) {
	tx, err := p.db.Begin(ctx)
	if err != nil {
		return nil, err
	}
	defer tx.Rollback(ctx)
	if _, _, err = lockTwoFactorUser(ctx, tx, userID); err != nil {
		return nil, err
	}
	// Keep current session even if an old tab races another revocation.
	// RETURNING gives Redis the exact revoked sessions instead of flushing every
	// other device's positive cache (or invalidating this device).
	rows, err := tx.Query(ctx, `
		DELETE FROM auth_sessions
		WHERE user_id=$1 AND token_hash<>$2
		  AND EXISTS(
		    SELECT 1 FROM auth_sessions
		    WHERE token_hash=$2 AND user_id=$1 AND expires_at>NOW()
		  )
		RETURNING session_id::text
	`, userID, tokenHash)
	if err != nil {
		return nil, err
	}
	var ids []string
	for rows.Next() {
		var id string
		if err := rows.Scan(&id); err != nil {
			rows.Close()
			return nil, err
		}
		ids = append(ids, id)
	}
	rows.Close()
	if err = rows.Err(); err != nil {
		return nil, err
	}
	if len(ids) > 0 {
		if err = recordSecurityAction(ctx, tx, userID, "other_session_revoked", audit); err != nil {
			return nil, err
		}
	}
	return ids, tx.Commit(ctx)
}
