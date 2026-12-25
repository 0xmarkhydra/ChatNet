package main

import (
	"encoding/json"
	"net/http"
	"strings"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/languagecatalog"
)

func (s *server) getTranslationPreferences(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())

	_, _ = s.db.Exec(r.Context(), `
		INSERT INTO user_preferences(user_id, translation_target, auto_translate)
		VALUES($1, 'en', TRUE)
		ON CONFLICT(user_id) DO NOTHING`, claims.UserID)

	var target string
	var auto bool
	if err := s.db.QueryRow(r.Context(), `
		SELECT translation_target, auto_translate
		FROM user_preferences
		WHERE user_id=$1`, claims.UserID).Scan(&target, &auto); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load translation preferences")
		return
	}

	httpx.JSON(w, http.StatusOK, map[string]any{
		"targetLanguage": target,
		"autoTranslate":  auto,
	})
}

func (s *server) updateTranslationPreferences(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())

	var body struct {
		TargetLanguage string `json:"targetLanguage"`
		AutoTranslate  bool   `json:"autoTranslate"`
	}
	if json.NewDecoder(r.Body).Decode(&body) != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid body")
		return
	}

	target := strings.ToLower(strings.TrimSpace(body.TargetLanguage))
	if !validTranslationTarget(target) {
		httpx.Error(w, http.StatusBadRequest, "unsupported translation language")
		return
	}

	_, err := s.db.Exec(r.Context(), `
		INSERT INTO user_preferences(user_id, translation_target, auto_translate, updated_at)
		VALUES($1,$2,$3,NOW())
		ON CONFLICT(user_id) DO UPDATE SET
			translation_target=EXCLUDED.translation_target,
			auto_translate=EXCLUDED.auto_translate,
			updated_at=NOW()`,
		claims.UserID, target, body.AutoTranslate)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot save translation preferences")
		return
	}

	httpx.JSON(w, http.StatusOK, map[string]any{
		"targetLanguage": target,
		"autoTranslate":  body.AutoTranslate,
	})
}

func validTranslationTarget(value string) bool {
	return languagecatalog.Valid(value)
}
