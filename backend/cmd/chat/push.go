package main

import (
	"context"
	"encoding/json"
	"log"
	"net/http"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/onesignalx"
)

func (s *server) pushConfig(w http.ResponseWriter, r *http.Request) {
	appID := s.push.AppID()
	httpx.JSON(w, http.StatusOK, map[string]any{
		"configured": s.push.Configured(),
		"appId":      appID,
	})
}

func (s *server) upsertPushSubscription(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	var body struct {
		SubscriptionID string `json:"subscriptionId"`
	}
	if json.NewDecoder(r.Body).Decode(&body) != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid body")
		return
	}
	id := strings.TrimSpace(body.SubscriptionID)
	if id == "" {
		httpx.Error(w, http.StatusBadRequest, "subscriptionId is required")
		return
	}
	_, err := s.db.Exec(r.Context(), `
		INSERT INTO push_subscriptions(subscription_id,user_id,updated_at)
		VALUES($1,$2,NOW())
		ON CONFLICT(subscription_id) DO UPDATE SET
			user_id=EXCLUDED.user_id,
			updated_at=NOW()`, id, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid subscriptionId")
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (s *server) deletePushSubscription(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	var body struct {
		SubscriptionID string `json:"subscriptionId"`
	}
	if json.NewDecoder(r.Body).Decode(&body) != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid body")
		return
	}
	id := strings.TrimSpace(body.SubscriptionID)
	if id != "" {
		if _, err := s.db.Exec(r.Context(),
			`DELETE FROM push_subscriptions WHERE subscription_id=$1 AND user_id=$2`,
			id, claims.UserID); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot remove push subscription")
			return
		}
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (s *server) testPushNotification(w http.ResponseWriter, r *http.Request) {
	if !s.push.Configured() {
		httpx.Error(w, http.StatusServiceUnavailable, "push notification is not configured")
		return
	}

	claims, _ := authx.ClaimsFromContext(r.Context())

	rows, err := s.db.Query(r.Context(), `
		SELECT subscription_id::text
		FROM push_subscriptions
		WHERE user_id=$1
		ORDER BY updated_at DESC`, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load push subscriptions")
		return
	}
	defer rows.Close()

	subscriptionIDs := []string{}
	for rows.Next() {
		var id string
		if rows.Scan(&id) == nil && id != "" {
			subscriptionIDs = append(subscriptionIDs, id)
		}
	}
	if len(subscriptionIDs) == 0 {
		httpx.Error(w, http.StatusConflict, "no push subscription registered")
		return
	}

	ctx, cancel := context.WithTimeout(r.Context(), 8*time.Second)
	defer cancel()
	locale, err := onesignalx.LoadPushLocale(ctx, s.db, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "cannot load push language")
		return
	}
	if err := s.push.SendToSubscriptions(ctx, subscriptionIDs, onesignalx.LocalizeNotification(onesignalx.Notification{
		Title:      "ChatNet",
		MessageKey: "push.test",
		URL:        "https://chat.codelocal.cloud/",
		Data:       map[string]any{"type": "push.test"},
	}, locale)); err != nil {
		log.Printf("onesignal test notification failed user=%d: %v", claims.UserID, err)
		httpx.Error(w, http.StatusBadGateway, "cannot send test notification")
		return
	}

	httpx.JSON(w, http.StatusOK, map[string]any{
		"ok":         true,
		"recipients": len(subscriptionIDs),
	})
}

func (s *server) sendPushAsync(userIDs []int64, notification onesignalx.Notification) {
	if !s.push.Configured() || len(userIDs) == 0 {
		return
	}
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
		defer cancel()

		var category onesignalx.Category
		switch notification.Data["type"] {
		case "friend.request", "friend.accepted":
			category = onesignalx.FriendRequests
		case "conversation.created", "group.activity", "group.member.added", "group.member.removed":
			category = onesignalx.GroupMessages
		case "message":
			id, ok := notification.Data["conversationId"].(int64)
			if !ok {
				return
			}
			var roomType string
			if err := s.db.QueryRow(ctx, `SELECT type FROM conversations WHERE id=$1`, id).Scan(&roomType); err != nil {
				log.Printf("cannot classify push notification: %T", err)
				return
			}
			category = onesignalx.DirectMessages
			if roomType == "group" {
				category = onesignalx.GroupMessages
			}
		default:
			return
		}
		if err := s.push.SendForUsers(ctx, s.db, userIDs, category, notification); err != nil {
			log.Printf("chat push notification failed: %T", err)
		}
	}()
}
