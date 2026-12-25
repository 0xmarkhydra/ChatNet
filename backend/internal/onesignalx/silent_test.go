package onesignalx

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"strings"
	"testing"
)

type silentTestTransport func(*http.Request) (*http.Response, error)

func (f silentTestTransport) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }
func TestSilentNotificationPayload(t *testing.T) {
	t.Setenv("ONESIGNAL_SILENT_ANDROID_CHANNEL_ID", "")
	c := New("fixture", "fixture")
	var calls int
	var payload map[string]any
	c.http.Transport = silentTestTransport(func(r *http.Request) (*http.Response, error) {
		calls++
		payload = nil
		if err := json.NewDecoder(r.Body).Decode(&payload); err != nil {
			return nil, err
		}
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(`{"id":"fixture"}`)), Header: make(http.Header)}, nil
	})
	n := Notification{Title: "fixture", Body: "quiet", Silent: true}
	if err := c.SendToSubscriptions(context.Background(), []string{"fixture"}, n); err == nil || calls != 0 {
		t.Fatal("unconfigured silent push must not send")
	}
	c.silentAndroidChannel = "00000000-0000-4000-8000-000000000092"
	if err := c.SendToSubscriptions(context.Background(), []string{"fixture"}, privateNotification(n)); err != nil {
		t.Fatal(err)
	}
	if calls != 1 || payload["ios_sound"] != "nil" || payload["android_channel_id"] != c.silentAndroidChannel || payload["is_any_web"] != false {
		t.Fatal(payload)
	}
	n.Silent = false
	n.URL = "https://example.invalid/?conversation=1"
	if err := c.SendToSubscriptions(context.Background(), []string{"fixture"}, n); err != nil {
		t.Fatal(err)
	}
	if calls != 2 || payload["ios_sound"] != nil || payload["android_sound"] != nil || payload["android_channel_id"] != nil {
		t.Fatal(payload)
	}
	if _, ok := payload["url"]; ok || payload["web_url"] != n.URL {
		t.Fatal("link must target web subscriptions only", payload)
	}
}
