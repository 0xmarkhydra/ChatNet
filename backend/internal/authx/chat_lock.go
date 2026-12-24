package authx

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"fmt"

	"github.com/redis/go-redis/v9"
)

// ChatLockSession identifies a session without revealing its ID, so it can
// travel inside a media URL.
func ChatLockSession(sessionID string) string {
	if sessionID == "" {
		return ""
	}
	digest := sha256.Sum256([]byte("chat-lock-session:" + sessionID))
	return hex.EncodeToString(digest[:16])
}

// ChatLockKey holds "1" while the session may open the user's locked chats.
func ChatLockKey(userID int64, session string) string {
	return fmt.Sprintf("chatnet:chatlock:%d:%s", userID, session)
}

// ChatLockUnlocked fails closed: without Redis or a session, chats stay locked.
func ChatLockUnlocked(ctx context.Context, rdb *redis.Client, userID int64, session string) bool {
	if rdb == nil || session == "" {
		return false
	}
	value, err := rdb.Get(ctx, ChatLockKey(userID, session)).Result()
	return err == nil && value == "1"
}
