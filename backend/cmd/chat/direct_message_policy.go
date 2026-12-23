package main

import (
	"context"
	"errors"

	"github.com/jackc/pgx/v5"
)

// A recipient can restrict first contact to accepted friends. Having merely
// created a direct room or sent unsolicited messages does not establish consent:
// the recipient must have sent a message in that room themselves.
func directMessageAllowedForPeer(ctx context.Context, tx pgx.Tx, sender, peer, room int64) (bool, error) {
	if peer <= 0 || peer == sender {
		return false, nil
	}
	var choice string
	err := tx.QueryRow(ctx, "SELECT who_can_message FROM users WHERE id=$1", peer).Scan(&choice)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	if choice == "everyone" {
		return true, nil
	}
	// Read committed friendship at authorization time without introducing
	// user-row locks after conversation membership locks.
	var friend int64
	err = tx.QueryRow(ctx, `SELECT user_low FROM friend_connections WHERE user_low=LEAST($1::bigint,$2::bigint)
 AND user_high=GREATEST($1::bigint,$2::bigint) AND status='accepted'`, sender, peer).Scan(&friend)
	if err == nil {
		return true, nil
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return false, err
	}
	if room == 0 {
		return false, nil
	}
	var replied bool
	err = tx.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM messages WHERE conversation_id=$1 AND user_id=$2)
 OR EXISTS(SELECT 1 FROM e2ee_mls_events WHERE conversation_id=$1 AND sender_user_id=$2 AND event_type='application')`, room, peer).Scan(&replied)
	return replied, err
}

func directMessageAllowed(ctx context.Context, tx pgx.Tx, room, sender int64) (bool, error) {
	var kind string
	var peer int64
	err := tx.QueryRow(ctx, `SELECT CASE WHEN c.saved_owner_id IS NOT NULL THEN 'saved' ELSE c.type END,COALESCE((SELECT cm.user_id FROM conversation_members cm
 WHERE cm.conversation_id=c.id AND cm.user_id<>$2 ORDER BY cm.user_id LIMIT 1),0)
 FROM conversations c WHERE c.id=$1`, room, sender).Scan(&kind, &peer)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	if kind != "direct" {
		return true, nil
	}
	return directMessageAllowedForPeer(ctx, tx, sender, peer, room)
}
