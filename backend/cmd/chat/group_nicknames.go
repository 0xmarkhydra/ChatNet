package main

import (
	"encoding/json"
	"io"
	"net/http"
	"strings"
	"unicode"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
)

func validGroupNickname(s string) (string, bool) {
	if !utf8.ValidString(s) {
		return "", false
	}
	for _, r := range s {
		if unicode.IsControl(r) || unicode.Is(unicode.Zl, r) || unicode.Is(unicode.Zp, r) {
			return "", false
		}
	}
	s = strings.TrimSpace(s)
	return s, utf8.RuneCountInString(s) <= 64
}

func canSetGroupNickname(actorRole, targetRole string, self bool) bool {
	if !validGroupRole(actorRole) || !validGroupRole(targetRole) {
		return false
	}
	return self || actorRole == "owner" || (actorRole == "admin" && targetRole != "owner")
}

func validGroupRole(role string) bool { return role == "owner" || role == "admin" || role == "member" }

func (s *server) setGroupNickname(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	targetID, ok := parseID(w, r.PathValue("userId"))
	if !ok {
		return
	}
	var body struct {
		Nickname *string `json:"nickname"`
	}
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096))
	d.DisallowUnknownFields()
	if d.Decode(&body) != nil || d.Decode(new(any)) != io.EOF || body.Nickname == nil {
		httpx.Error(w, 400, "nickname is required")
		return
	}
	nickname, ok := validGroupNickname(*body.Nickname)
	if !ok {
		httpx.Error(w, 400, "nickname must be at most 64 characters without control characters")
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 500, "cannot update group nickname")
		return
	}
	defer tx.Rollback(r.Context())
	actor, _, err := groupGovernanceTx(r.Context(), tx, id, claims.UserID, true)
	if err != nil {
		httpx.Error(w, 403, "group membership required")
		return
	}
	var target, previous string
	err = tx.QueryRow(r.Context(), `SELECT role,nickname FROM conversation_members WHERE conversation_id=$1 AND user_id=$2 FOR UPDATE`, id, targetID).Scan(&target, &previous)
	if err != nil || !canSetGroupNickname(actor, target, claims.UserID == targetID) {
		httpx.Error(w, 403, "group nickname permission required")
		return
	}
	if previous != nickname {
		if _, err = tx.Exec(r.Context(), `UPDATE conversation_members SET nickname=$3 WHERE conversation_id=$1 AND user_id=$2`, id, targetID, nickname); err != nil {
			httpx.Error(w, 500, "cannot update group nickname")
			return
		}
		if claims.UserID != targetID {
			if err = writeGroupAudit(r.Context(), tx, id, claims.UserID, "member.nickname.updated", &targetID, map[string]any{"removed": nickname == ""}); err != nil {
				httpx.Error(w, 500, "cannot record nickname change")
				return
			}
		}
	}
	if err = tx.Commit(r.Context()); err != nil {
		httpx.Error(w, 500, "cannot update group nickname")
		return
	}
	if previous != nickname {
		s.publishConversationEvent(r.Context(), s.memberIDs(r.Context(), id), realtimeEvent{Type: "conversation.updated", ConversationID: id})
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, map[string]any{"userId": targetID, "nickname": nickname})
}
