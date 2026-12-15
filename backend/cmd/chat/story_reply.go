package main

import (
    "crypto/sha256"
    "encoding/hex"
    "errors"
    "fmt"
    "net/http"

    "chatnet/internal/httpx"
    "chatnet/internal/mediax"
    "github.com/jackc/pgx/v5"
)

// Preserve the exact fingerprints of legacy message requests. Story references
// participate in the immutable identity of a new request.
func messageRequestFingerprintStory(conversationID int64, text string, replyTo *int64, attachments []mediax.AttachmentInput, forwarded bool, channelID int64, storyID *int64) string {
    base := messageRequestFingerprintForwarded(conversationID, text, replyTo, attachments, forwarded, channelID)
    if storyID == nil { return base }
    digest := sha256.Sum256([]byte(fmt.Sprintf("story:%d:%s", *storyID, base)))
    return hex.EncodeToString(digest[:])
}

// A Story reply may only target the active Story of the other participant in
// a direct conversation. Do not copy the Story content or media credentials.
// A successful retry is looked up before this check, even after expiry.
func (s *server) validateStoryReply(w http.ResponseWriter, r *http.Request, tx pgx.Tx, conversationID, senderID, storyID int64) bool {
    var id int64
    err := tx.QueryRow(r.Context(), `
        SELECT st.id FROM stories st
        JOIN conversations c ON c.id=$1 AND c.type='direct'
        JOIN conversation_members peer ON peer.conversation_id=c.id AND peer.user_id=st.user_id
        WHERE st.id=$3 AND st.user_id<>$2 AND st.expires_at>NOW()
          AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE
            (b.blocker_id=$2 AND b.blocked_id=st.user_id) OR
            (b.blocker_id=st.user_id AND b.blocked_id=$2))
        FOR SHARE OF st, peer
    `, conversationID, senderID, storyID).Scan(&id)
    if errors.Is(err, pgx.ErrNoRows) {
        httpx.Error(w, http.StatusNotFound, "story not available")
        return false
    }
    if err != nil {
        httpx.Error(w, http.StatusInternalServerError, "cannot verify story reply")
        return false
    }
    return true
}
