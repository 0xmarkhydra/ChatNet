package main

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
)

func (s *server) presignMedia(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	const maxMetadataBytes = 8 << 10
	data, err := io.ReadAll(http.MaxBytesReader(w, r.Body, maxMetadataBytes))
	if err != nil {
		var maxBytesError *http.MaxBytesError
		if errors.As(err, &maxBytesError) {
			httpx.Error(w, http.StatusRequestEntityTooLarge, "request body too large")
			return
		}
		httpx.Error(w, http.StatusBadRequest, "invalid body")
		return
	}
	var body mediax.UploadRequest
	if err := json.Unmarshal(data, &body); err != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid body")
		return
	}
	ticket, err := mediax.Presign(s.storage, claims.UserID, body)
	if err != nil {
		status := http.StatusBadRequest
		if s.storage == nil || !s.storage.Configured() {
			status = http.StatusServiceUnavailable
		}
		httpx.Error(w, status, err.Error())
		return
	}
	ticket.RelayToken = s.mediaRelayToken(claims.UserID, ticket.StorageRef, body.SizeBytes, body.ContentType, ticket.ExpiresAt)
	httpx.JSON(w, http.StatusOK, ticket)
}
