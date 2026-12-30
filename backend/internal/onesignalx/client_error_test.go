package onesignalx

import (
	"bytes"
	"context"
	"io"
	"log"
	"net/http"
	"os"
	"strings"
	"testing"
)

func TestSendToSubscriptionsFilteredErrors(t *testing.T) {
	for _, tc := range []struct {
		name   string
		status int
		body   string
		want   string
		logged string
	}{
		{"known array", 400, `{"errors":["All included players are not subscribed"]}`, "onesignal status=400 code=no_subscribed_recipients", ""},
		{"known object", 400, `{"errors":{"invalid_player_ids":["fake-device-id"]},"app_id":"fake-app-id","contents":"fake-message","key":"fake-key"}`, "onesignal status=400 code=invalid_player_ids", ""},
		{"unknown", 400, `{"errors":["fake-device-id fake-app-id fake-message fake-key"]}`, "onesignal status=400", ""},
		{"malformed", 400, `{"errors":[`, "onesignal status=400", ""},
		{"empty", 400, "", "onesignal status=400", ""},
		{"oversized", 400, `{"errors":["All included players are not subscribed"]}` + strings.Repeat(" ", 64<<10), "onesignal status=400", ""},
		{"no recipients at 200", 200, `{"id":"","errors":["All included players are not subscribed"]}`, "", "onesignal status=200 code=no_subscribed_recipients\n"},
		{"some invalid at 200", 200, `{"id":"fake-id","errors":{"invalid_player_ids":["fake-device-id"]},"app_id":"fake-app-id","contents":"fake-message","key":"fake-key"}`, "", "onesignal status=200 code=invalid_player_ids\n"},
		{"unknown at 200", 200, `{"errors":["fake-device-id fake-app-id fake-message fake-key"]}`, "", ""},
		{"success", 200, `{"id":"fake-id"}`, "", ""},
	} {
		t.Run(tc.name, func(t *testing.T) {
			var logged bytes.Buffer
			flags := log.Flags()
			log.SetOutput(&logged)
			log.SetFlags(0)
			defer func() { log.SetOutput(os.Stderr); log.SetFlags(flags) }()
			c := New("fake-app-id", "fake-key")
			reader := strings.NewReader(tc.body)
			c.http.Transport = silentTestTransport(func(r *http.Request) (*http.Response, error) {
				return &http.Response{StatusCode: tc.status, Body: io.NopCloser(reader), Header: make(http.Header)}, nil
			})
			err := c.SendToSubscriptions(context.Background(), []string{"fake-device-id"}, Notification{Body: "fake-message"})
			got := ""
			if err != nil {
				got = err.Error()
			}
			if got != tc.want {
				t.Fatalf("unexpected error: %q, want %q", got, tc.want)
			}
			if logged.String() != tc.logged {
				t.Fatalf("unexpected log: %q, want %q", logged.String(), tc.logged)
			}
			if len(tc.body)-reader.Len() > 64<<10 {
				t.Fatal("response read exceeded limit")
			}
		})
	}
}
