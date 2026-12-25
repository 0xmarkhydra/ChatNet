package onesignalx

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"log"
	"net/http"
	"os"
	"regexp"
	"slices"
	"strings"
	"time"
)

type Client struct {
	appID                string
	apiKey               string
	http                 *http.Client
	silentAndroidChannel string
}

type Notification struct {
	Title      string
	Body       string
	URL        string
	Data       map[string]any
	Silent     bool
	MessageKey string
	Args       []string
	locale     string
}

func New(appID, apiKey string) *Client {
	return &Client{
		appID:                strings.TrimSpace(appID),
		apiKey:               strings.TrimSpace(apiKey),
		http:                 &http.Client{Timeout: 12 * time.Second},
		silentAndroidChannel: strings.TrimSpace(os.Getenv("ONESIGNAL_SILENT_ANDROID_CHANNEL_ID")),
	}
}

func (c *Client) Configured() bool {
	return c != nil && c.appID != "" && c.apiKey != ""
}

func (c *Client) AppID() string {
	if c == nil {
		return ""
	}
	return c.appID
}

var silentChannelPattern = regexp.MustCompile(`^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$`)

func (c *Client) SendToSubscriptions(ctx context.Context, subscriptionIDs []string, n Notification) error {
	if !c.Configured() || len(subscriptionIDs) == 0 {
		return nil
	}

	ids := make([]string, 0, len(subscriptionIDs))
	seen := map[string]struct{}{}
	for _, id := range subscriptionIDs {
		id = strings.TrimSpace(id)
		if id == "" {
			continue
		}
		if _, ok := seen[id]; ok {
			continue
		}
		seen[id] = struct{}{}
		ids = append(ids, id)
	}
	if len(ids) == 0 {
		return nil
	}

	n = LocalizeNotification(n, n.locale)
	// The account's app locale is authoritative. OneSignal requires en even
	// for other languages; using the same chosen text as fallback also handles
	// a subscription whose device language differs from the app preference.
	headings := map[string]string{"en": strings.TrimSpace(n.Title)}
	contents := map[string]string{"en": strings.TrimSpace(n.Body)}
	if n.locale != "en" {
		code := n.locale
		if code == "zh" {
			code = "zh-Hans"
		}
		headings[code] = headings["en"]
		contents[code] = contents["en"]
	}
	payload := map[string]any{
		"app_id":                   c.appID,
		"target_channel":           "push",
		"include_subscription_ids": ids,
		"headings":                 headings,
		"contents":                 contents,
	}
	if n.Silent {
		// Android 8+ requires a verified quiet category. Never fall back to the normal, potentially noisy channel.
		if !silentChannelPattern.MatchString(c.silentAndroidChannel) {
			return fmt.Errorf("silent push channel is not configured")
		}
		payload["ios_sound"] = "nil"
		payload["android_sound"] = "nil"
		payload["android_channel_id"] = c.silentAndroidChannel
		payload["is_ios"] = true
		payload["is_android"] = true
		payload["is_huawei"] = false
		payload["is_any_web"] = false
		payload["is_adm"] = false
		payload["is_wp_wns"] = false
	}
	if strings.TrimSpace(n.URL) != "" {
		// A plain "url" opens the browser on phones; the app routes from data.
		payload["web_url"] = n.URL
	}
	if len(n.Data) > 0 {
		payload["data"] = n.Data
	}

	raw, err := json.Marshal(payload)
	if err != nil {
		return err
	}

	req, err := http.NewRequestWithContext(ctx, http.MethodPost, "https://api.onesignal.com/notifications", bytes.NewReader(raw))
	if err != nil {
		return err
	}
	req.Header.Set("Content-Type", "application/json; charset=utf-8")
	req.Header.Set("Authorization", "Key "+c.apiKey)

	resp, err := c.http.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()

	code := responseErrorCode(resp.Body)
	if resp.StatusCode >= 200 && resp.StatusCode < 300 {
		if code != "" {
			log.Printf("onesignal status=%d code=%s", resp.StatusCode, code)
		}
		return nil
	}
	if code != "" {
		return fmt.Errorf("onesignal status=%d code=%s", resp.StatusCode, code)
	}
	return fmt.Errorf("onesignal status=%d", resp.StatusCode)
}

// responseErrorCode names a known delivery problem without exposing the body,
// which can hold device IDs.
func responseErrorCode(r io.Reader) string {
	body, err := io.ReadAll(io.LimitReader(r, 64<<10))
	if err != nil || len(body) == 64<<10 {
		return ""
	}
	var response struct {
		Errors json.RawMessage `json:"errors"`
	}
	if json.Unmarshal(body, &response) != nil {
		return ""
	}
	var messages []string
	if json.Unmarshal(response.Errors, &messages) == nil && slices.Contains(messages, "All included players are not subscribed") {
		return "no_subscribed_recipients"
	}
	var fields struct {
		InvalidPlayerIDs []string `json:"invalid_player_ids"`
	}
	if json.Unmarshal(response.Errors, &fields) == nil && len(fields.InvalidPlayerIDs) > 0 {
		return "invalid_player_ids"
	}
	return ""
}

func Preview(text string, maxRunes int) string {
	text = strings.TrimSpace(text)
	runes := []rune(text)
	if len(runes) <= maxRunes {
		return text
	}
	return string(runes[:maxRunes]) + "…"
}
