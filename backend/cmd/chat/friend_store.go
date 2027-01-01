package main

import (
	"context"
	"errors"

	"github.com/jackc/pgx/v5/pgxpool"

	contactsdomain "chatnet/cmd/chat/internal/contacts"
)

var (
	errFriendRequestLimit  = errors.New("daily friend request limit reached")
	errFriendRequestUnsafe = errors.New("cannot send friend request")
	errFriendRequestRecord = errors.New("cannot record friend request")
	errFriendRequestSave   = errors.New("cannot save friend request")
)

// friendRow is one friend_connections row joined with the other user.
type friendRow struct {
	contactsdomain.FriendConnection
	ShowOnline  bool
	RequestedBy int64
}

// friendStore owns the friend_connections and friend_request_events SQL.
// Presence, events and push stay in friends.go.
type friendStore struct {
	db *pgxpool.Pool
}

func (s *server) friends() friendStore { return friendStore{db: s.db} }

// connection hides the row when either side has blocked the other.
func (f friendStore) connection(ctx context.Context, userID, otherID int64) (friendRow, error) {
	var row friendRow
	err := f.db.QueryRow(ctx, `
		SELECT u.id,u.username,u.display_name,u.show_online_status,fc.status,fc.requested_by,fc.updated_at
		FROM friend_connections fc
		JOIN users u ON u.id=$2
		WHERE fc.user_low=LEAST($1,$2)
		  AND fc.user_high=GREATEST($1,$2)
		  AND ($1=fc.user_low OR $1=fc.user_high)
		  AND NOT EXISTS (
		    SELECT 1 FROM user_blocks b WHERE
		      (b.blocker_id=$1 AND b.blocked_id=$2)
		      OR (b.blocked_id=$1 AND b.blocker_id=$2)
		  )
	`, userID, otherID).Scan(&row.ID, &row.Username, &row.DisplayName, &row.ShowOnline,
		&row.Status, &row.RequestedBy, &row.UpdatedAt)
	return row, err
}

// accepted lists accepted friends, including blocked ones flagged both ways,
// newest first. A row that fails to scan is skipped, as before.
func (f friendStore) accepted(ctx context.Context, userID int64) ([]friendRow, error) {
	rows, err := f.db.Query(ctx, `
		SELECT u.id,u.username,u.display_name,u.show_online_status,fc.updated_at,
		       EXISTS(SELECT 1 FROM user_blocks b WHERE b.blocker_id=$1 AND b.blocked_id=u.id),
		       EXISTS(SELECT 1 FROM user_blocks b WHERE b.blocker_id=u.id AND b.blocked_id=$1)
		FROM friend_connections fc
		JOIN users u ON u.id=CASE WHEN fc.user_low=$1 THEN fc.user_high ELSE fc.user_low END
		WHERE fc.status='accepted'
		  AND ($1=fc.user_low OR $1=fc.user_high)
		ORDER BY fc.updated_at DESC,u.username ASC
	`, userID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	items := []friendRow{}
	for rows.Next() {
		var row friendRow
		if err := rows.Scan(&row.ID, &row.Username, &row.DisplayName, &row.ShowOnline, &row.UpdatedAt,
			&row.BlockedByMe, &row.BlockedByOther); err != nil {
			continue
		}
		row.Status = "accepted"
		items = append(items, row)
	}
	return items, nil
}

// pending lists open requests in both directions, hiding blocked pairs.
func (f friendStore) pending(ctx context.Context, userID int64) ([]friendRow, error) {
	rows, err := f.db.Query(ctx, `
		SELECT u.id,u.username,u.display_name,u.show_online_status,fc.requested_by,fc.updated_at
		FROM friend_connections fc
		JOIN users u ON u.id=CASE WHEN fc.user_low=$1 THEN fc.user_high ELSE fc.user_low END
		WHERE fc.status='pending'
		  AND ($1=fc.user_low OR $1=fc.user_high)
		  AND NOT EXISTS (
		    SELECT 1 FROM user_blocks b WHERE
		      (b.blocker_id=$1 AND b.blocked_id=u.id)
		      OR (b.blocked_id=$1 AND b.blocker_id=u.id)
		  )
		ORDER BY fc.updated_at DESC
	`, userID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	items := []friendRow{}
	for rows.Next() {
		var row friendRow
		if err := rows.Scan(&row.ID, &row.Username, &row.DisplayName, &row.ShowOnline,
			&row.RequestedBy, &row.UpdatedAt); err != nil {
			continue
		}
		row.Status = "pending"
		items = append(items, row)
	}
	return items, nil
}

func (f friendStore) userExists(ctx context.Context, userID int64) bool {
	var username string
	return f.db.QueryRow(ctx, `SELECT username FROM users WHERE id=$1`, userID).Scan(&username) == nil
}

// request creates a pending request and reports whether a new row was made.
// Requests are serialized per sender so send, cancel and re-send, or several
// API instances, cannot get around the rolling 24-hour budget.
func (f friendStore) request(ctx context.Context, senderID, otherID int64, dailyLimit int) (bool, error) {
	low, high := orderedUserPair(senderID, otherID)
	tx, err := f.db.Begin(ctx)
	if err != nil {
		return false, errFriendRequestUnsafe
	}
	defer tx.Rollback(ctx)
	if _, err := tx.Exec(ctx, "SELECT pg_advisory_xact_lock($1::bigint)", senderID); err != nil {
		return false, errFriendRequestUnsafe
	}
	var alreadyConnected bool
	if err := tx.QueryRow(ctx, `
		SELECT EXISTS(SELECT 1 FROM friend_connections
			WHERE user_low=$1 AND user_high=$2)`, low, high).Scan(&alreadyConnected); err != nil {
		return false, errFriendRequestUnsafe
	}
	if !alreadyConnected {
		var issuedToday int
		if err := tx.QueryRow(ctx, `
			SELECT COUNT(*) FROM friend_request_events
			WHERE sender_id=$1 AND created_at>NOW()-INTERVAL '24 hours'
		`, senderID).Scan(&issuedToday); err != nil {
			return false, errFriendRequestUnsafe
		}
		if issuedToday >= dailyLimit {
			return false, errFriendRequestLimit
		}
	}
	tag, err := tx.Exec(ctx, `
		INSERT INTO friend_connections(user_low,user_high,requested_by,status,updated_at)
		SELECT $1,$2,$3,'pending',NOW()
		WHERE EXISTS(SELECT 1 FROM users WHERE id=$4 AND allow_friend_requests)
		  AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE
		       (b.blocker_id=$3 AND b.blocked_id=$4) OR
		       (b.blocker_id=$4 AND b.blocked_id=$3))
		ON CONFLICT(user_low,user_high) DO NOTHING
	`, low, high, senderID, otherID)
	if err != nil {
		return false, errFriendRequestUnsafe
	}
	created := tag.RowsAffected() > 0
	if created {
		if _, err := tx.Exec(ctx, `
			INSERT INTO friend_request_events(sender_id,recipient_id)
			VALUES($1,$2)`, senderID, otherID); err != nil {
			return false, errFriendRequestRecord
		}
	}
	if err := tx.Commit(ctx); err != nil {
		return false, errFriendRequestSave
	}
	return created, nil
}

// accept turns an incoming pending request into a friendship. It reports
// false when there is no such request or either side has blocked the other.
func (f friendStore) accept(ctx context.Context, userID, otherID int64) (bool, error) {
	low, high := orderedUserPair(userID, otherID)
	tag, err := f.db.Exec(ctx, `
		UPDATE friend_connections
		SET status='accepted',updated_at=NOW()
		WHERE user_low=$1 AND user_high=$2
		  AND status='pending'
		  AND requested_by<>$3
		  AND NOT EXISTS (
		    SELECT 1 FROM user_blocks b WHERE
		      (b.blocker_id=$3 AND b.blocked_id=CASE WHEN $3=$1 THEN $2 ELSE $1 END)
		      OR (b.blocked_id=$3 AND b.blocker_id=CASE WHEN $3=$1 THEN $2 ELSE $1 END)
		  )
	`, low, high, userID)
	return err == nil && tag.RowsAffected() > 0, err
}

// remove deletes the connection. An empty direction removes whatever exists;
// otherwise only a row in that state is removed.
func (f friendStore) remove(ctx context.Context, userID, otherID int64, direction string) (bool, error) {
	low, high := orderedUserPair(userID, otherID)
	tag, err := f.db.Exec(ctx, `
		DELETE FROM friend_connections
		WHERE user_low=$1 AND user_high=$2
		  AND ($3='' OR ($3='accepted' AND status='accepted') OR (status='pending' AND (
		    ($3='outgoing' AND requested_by=$4) OR
		    ($3='incoming' AND requested_by<>$4)
		  )))
	`, low, high, direction, userID)
	return err == nil && tag.RowsAffected() > 0, err
}

func (row friendRow) directionFor(userID int64) string {
	if row.Status != "pending" {
		return ""
	}
	if row.RequestedBy == userID {
		return "outgoing"
	}
	return "incoming"
}
