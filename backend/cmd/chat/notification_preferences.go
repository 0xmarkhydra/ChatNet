package main

import (
	"encoding/json"
	"io"
	"net/http"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/onesignalx"
)

func decodeNotificationPreferences(w http.ResponseWriter, r *http.Request) (onesignalx.Preferences, *bool, *bool, bool) {
	var b struct {
		DirectMessages *bool `json:"directMessages"`
		GroupMessages  *bool `json:"groupMessages"`
		Calls          *bool `json:"calls"`
		FriendRequests *bool `json:"friendRequests"`
		PostActivity   *bool `json:"postActivity"`
		TravelActivity *bool `json:"travelActivity"`
		OrderActivity  *bool `json:"orderActivity"`
		ShowPreview    *bool `json:"showPreview"`
		QuietHours     *struct {
			Enabled  *bool   `json:"enabled"`
			Start    *string `json:"start"`
			End      *string `json:"end"`
			TimeZone *string `json:"timeZone"`
		} `json:"quietHours"`
	}
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096))
	d.DisallowUnknownFields()
	if d.Decode(&b) != nil || d.Decode(new(any)) != io.EOF || b.DirectMessages == nil || b.GroupMessages == nil || b.Calls == nil || b.FriendRequests == nil || b.PostActivity == nil || b.ShowPreview == nil || b.QuietHours == nil || b.QuietHours.Enabled == nil || b.QuietHours.Start == nil || b.QuietHours.End == nil || b.QuietHours.TimeZone == nil {
		httpx.Error(w, 400, "all notification preferences are required")
		return onesignalx.Preferences{}, nil, nil, false
	}
	p := onesignalx.Preferences{DirectMessages: *b.DirectMessages, GroupMessages: *b.GroupMessages, Calls: *b.Calls, FriendRequests: *b.FriendRequests, PostActivity: *b.PostActivity, ShowPreview: *b.ShowPreview, QuietHours: onesignalx.QuietHours{Enabled: *b.QuietHours.Enabled, Start: *b.QuietHours.Start, End: *b.QuietHours.End, TimeZone: *b.QuietHours.TimeZone}}
	if !p.Valid() {
		httpx.Error(w, 400, "invalid quiet hours or time zone")
		return onesignalx.Preferences{}, nil, nil, false
	}
	return p, b.TravelActivity, b.OrderActivity, true
}

func (s *server) getNotificationPreferences(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	p, err := onesignalx.LoadPreferences(r.Context(), s.db, claims.UserID)
	if err != nil {
		httpx.Error(w, 500, "cannot load notification preferences")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, p)
}

func (s *server) putNotificationPreferences(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	p, travelActivity, orderActivity, ok := decodeNotificationPreferences(w, r)
	if !ok {
		return
	}
	p, err := onesignalx.SavePreferences(r.Context(), s.db, claims.UserID, p, travelActivity, orderActivity)
	if err != nil {
		httpx.Error(w, 500, "cannot save notification preferences")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, p)
}
