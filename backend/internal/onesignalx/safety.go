package onesignalx

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

// SendSafetyForUser reports provider acceptance, never device delivery.
// The text and data never name the sender: this path ignores preview settings.
// Emergency help bypasses app notification preferences, not OS-level controls.
func (c *Client) SendSafetyForUser(ctx context.Context, db *pgxpool.Pool, userID int64, kind string, alertID, notificationID int64, key string) string {
	if !c.Configured() {
		return "unavailable"
	}
	if kind != "help" {
		p, err := LoadPreferences(ctx, db, userID)
		if err != nil {
			return "failed"
		}
		if !p.allows(DirectMessages, time.Now()) {
			return "skipped"
		}
	}
	rows, err := db.Query(ctx, "SELECT subscription_id::text FROM push_subscriptions WHERE user_id=$1 ORDER BY subscription_id", userID)
	if err != nil {
		return "failed"
	}
	ids := []string{}
	for rows.Next() {
		var id string
		if rows.Scan(&id) != nil {
			rows.Close()
			return "failed"
		}
		ids = append(ids, id)
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		return "failed"
	}
	if len(ids) == 0 {
		return "no_subscription"
	}
	locale, err := LoadPushLocale(ctx, db, userID)
	if err != nil {
		return "failed"
	}
	// Recheck consent after reading preferences and subscriptions, immediately before transport.
	var eligible bool
	if db.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM visible_safety_alert_recipients WHERE alert_id=$1 AND user_id=$2)", alertID, userID).Scan(&eligible) != nil {
		return "failed"
	}
	if !eligible {
		return "revoked"
	}
	messageKey := "safety.safe"
	if kind == "help" {
		messageKey = "safety.help"
	}
	body := LocalizeNotification(Notification{MessageKey: messageKey}, locale).Body
	headings, contents := map[string]string{"en": "ChatNet"}, map[string]string{"en": body}
	if locale != "en" {
		code := locale
		if code == "zh" {
			code = "zh-Hans"
		}
		headings[code], contents[code] = "ChatNet", body
	}
	raw, err := json.Marshal(map[string]any{"app_id": c.appID, "target_channel": "push", "include_subscription_ids": ids, "headings": headings, "contents": contents, "data": map[string]any{"type": "safety.alert", "safetyAlertId": alertID, "notificationSource": "safety", "notificationId": notificationID}, "idempotency_key": key})
	if err != nil {
		return "failed"
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, "https://api.onesignal.com/notifications", bytes.NewReader(raw))
	if err != nil {
		return "failed"
	}
	req.Header.Set("Content-Type", "application/json; charset=utf-8")
	req.Header.Set("Authorization", "Key "+c.apiKey)
	resp, err := c.http.Do(req)
	if err != nil {
		return "unknown"
	}
	defer resp.Body.Close()
	if resp.StatusCode == 429 || resp.StatusCode >= 500 {
		return "unknown"
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return "failed"
	}
	var result struct {
		ID     string
		Errors json.RawMessage
	}
	if json.NewDecoder(io.LimitReader(resp.Body, 64<<10)).Decode(&result) != nil {
		return "unknown"
	}
	if result.ID == "" {
		return "failed"
	}
	if len(result.Errors) > 0 && string(result.Errors) != "null" && string(result.Errors) != "{}" && string(result.Errors) != "[]" {
		return "partial"
	}
	return "accepted"
}
