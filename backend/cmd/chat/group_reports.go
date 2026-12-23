package main

import (
	"encoding/json"
	"io"
	"net/http"
	"strings"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
)

func (s *server) reportGroup(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var in struct {
		Reason  string `json:"reason"`
		Details string `json:"details"`
	}
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 8*1024))
	d.DisallowUnknownFields()
	if d.Decode(&in) != nil || d.Decode(new(any)) != io.EOF {
		httpx.Error(w, 400, "invalid group report")
		return
	}
	in.Reason = strings.TrimSpace(in.Reason)
	in.Details = strings.TrimSpace(in.Details)
	if !utf8.ValidString(in.Reason) || !utf8.ValidString(in.Details) || utf8.RuneCountInString(in.Reason) < 1 || utf8.RuneCountInString(in.Reason) > 500 || utf8.RuneCountInString(in.Details) > 1000 || strings.ContainsRune(in.Reason, 0) || strings.ContainsRune(in.Details, 0) {
		httpx.Error(w, 400, "invalid group report")
		return
	}
	var result string
	if e := s.db.QueryRow(r.Context(), "SELECT report_chat_group($1,$2,$3,$4)", claims.UserID, id, in.Reason, in.Details).Scan(&result); e != nil {
		httpx.Error(w, 503, "cannot report group")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	switch result {
	case "not_found":
		httpx.Error(w, 404, "group not found")
	case "direct":
		httpx.Error(w, 400, "direct conversations cannot be reported as groups")
	case "limited":
		httpx.Error(w, 429, "daily group report limit reached")
	case "duplicate":
		httpx.JSON(w, 200, map[string]string{"status": "received"})
	case "created":
		httpx.JSON(w, 201, map[string]string{"status": "received"})
	default:
		httpx.Error(w, 503, "cannot report group")
	}
}
