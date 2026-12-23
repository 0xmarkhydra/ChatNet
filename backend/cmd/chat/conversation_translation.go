package main

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strings"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/languagecatalog"
	"github.com/jackc/pgx/v5"
)

type conversationTranslation struct {
	Mode                    string  `json:"mode"`
	TargetLanguage          *string `json:"targetLanguage,omitempty"`
	EffectiveTargetLanguage string  `json:"effectiveTargetLanguage"`
	EffectiveAutoTranslate  bool    `json:"effectiveAutoTranslate"`
	Encrypted               bool    `json:"encrypted"`
}

func (s *server) readConversationTranslation(ctx context.Context, room, viewer int64) (conversationTranslation, error) {
	var v conversationTranslation
	var roomType string
	e := s.db.QueryRow(ctx, "SELECT mode,target_language,effective_target,effective_auto,encrypted,room_type FROM conversation_translation_policy($1,$2)", room, viewer).Scan(&v.Mode, &v.TargetLanguage, &v.EffectiveTargetLanguage, &v.EffectiveAutoTranslate, &v.Encrypted, &roomType)
	if e == nil && roomType == "direct" && mlsAutoDefaultEnabled() {
		v.EffectiveAutoTranslate = false
	}
	return v, e
}
func (s *server) conversationTranslationSettings(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, _ := authx.ClaimsFromContext(r.Context())
	room, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	if r.Method == http.MethodPut {
		var in struct {
			Mode           string  `json:"mode"`
			TargetLanguage *string `json:"targetLanguage"`
		}
		d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1024))
		d.DisallowUnknownFields()
		if d.Decode(&in) != nil || d.Decode(new(any)) != io.EOF {
			httpx.Error(w, 400, "invalid translation settings")
			return
		}
		in.Mode = strings.TrimSpace(in.Mode)
		if in.Mode != "account" && in.Mode != "on" && in.Mode != "off" {
			httpx.Error(w, 400, "invalid translation mode")
			return
		}
		if in.TargetLanguage != nil {
			value := languagecatalog.Normalize(*in.TargetLanguage)
			if value == "" {
				in.TargetLanguage = nil
			} else if !languagecatalog.Valid(value) {
				httpx.Error(w, 400, "unsupported translation language")
				return
			} else {
				in.TargetLanguage = &value
			}
		}
		tag, e := s.db.Exec(r.Context(), `INSERT INTO conversation_translation_preferences(conversation_id,user_id,mode,target_language)
 SELECT cm.conversation_id,cm.user_id,$3,$4 FROM conversation_members cm WHERE cm.conversation_id=$1 AND cm.user_id=$2
 ON CONFLICT(conversation_id,user_id) DO UPDATE SET mode=EXCLUDED.mode,target_language=EXCLUDED.target_language`, room, claims.UserID, in.Mode, in.TargetLanguage)
		if e != nil {
			httpx.Error(w, 503, "translation settings unavailable")
			return
		}
		if tag.RowsAffected() == 0 {
			httpx.Error(w, 403, "not a conversation member")
			return
		}
		s.publishConversationEvent(r.Context(), []int64{claims.UserID}, realtimeEvent{Type: "conversation.updated", ConversationID: room})
	}
	v, e := s.readConversationTranslation(r.Context(), room, claims.UserID)
	if errors.Is(e, pgx.ErrNoRows) {
		httpx.Error(w, 403, "not a conversation member")
		return
	}
	if e != nil {
		httpx.Error(w, 503, "translation settings unavailable")
		return
	}
	httpx.JSON(w, 200, v)
}
