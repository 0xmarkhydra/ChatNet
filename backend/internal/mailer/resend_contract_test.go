package mailer

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strings"
	"testing"
	"time"
)

type mailFixtureTransport func(*http.Request) (*http.Response, error)

func (f mailFixtureTransport) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

type mailFixtureBody struct {
	remaining, read int
	closed          bool
}

func (b *mailFixtureBody) Read(p []byte) (int, error) {
	if b.remaining <= 0 {
		return 0, io.EOF
	}
	n := min(len(p), b.remaining)
	for i := 0; i < n; i++ {
		p[i] = 'x'
	}
	b.remaining -= n
	b.read += n
	return n, nil
}
func (b *mailFixtureBody) Close() error { b.closed = true; return nil }

func TestMailerConfigurationContract(t *testing.T) {
	for _, tc := range []struct{ k, from, want string }{{"", "sender@example.invalid", "RESEND_API_KEY is required"}, {"fixture", "   ", "CHATNET_EMAIL_FROM is required"}} {
		if _, err := New(tc.k, tc.from, ""); err == nil || err.Error() != tc.want {
			t.Fatalf("configuration error=%v", err)
		}
	}
	c, err := New(" fixture-key ", " sender@example.invalid ", " http://fixture.invalid/// ")
	if err != nil || c.APIKey != "fixture-key" || c.From != "sender@example.invalid" || c.APIBaseURL != "http://fixture.invalid" || c.HTTPClient.Timeout != 12*time.Second {
		t.Fatalf("configuration mismatch err=%v", err)
	}
	fallback, err := New("fixture-key", "sender@example.invalid", "")
	if err != nil || fallback.APIBaseURL != defaultAPIBaseURL {
		t.Fatal("default endpoint changed")
	}
	// Validation must fail before any HTTP transport call.
	c.HTTPClient = &http.Client{Transport: mailFixtureTransport(func(*http.Request) (*http.Response, error) {
		t.Fatal("invalid message reached transport")
		return nil, nil
	})}
	for _, msg := range []Message{{To: "", Subject: "fixture"}, {To: "fixture@example.invalid", Subject: " "}} {
		if err := c.Send(context.Background(), msg, ""); err == nil {
			t.Fatal("invalid message accepted")
		}
	}
	var nilClient *Client
	if err := nilClient.Send(context.Background(), Message{}, ""); err == nil {
		t.Fatal("nil mailer accepted")
	}
	c.APIBaseURL = ":// invalid"
	if err := c.Send(context.Background(), Message{To: "fixture@example.invalid", Subject: "fixture"}, ""); err == nil || err.Error() != "invalid mailer endpoint" {
		t.Fatalf("invalid endpoint error=%v", err)
	}
}
func TestMailerPayloadAndBoundedResponse(t *testing.T) {
	for _, code := range []int{200, 202, 204, 299, 400, 429, 503} {
		t.Run(fmt.Sprint(code), func(t *testing.T) {
			client, err := New("fixture-key", "sender@example.invalid", "http://fixture.invalid")
			if err != nil {
				t.Fatal(err)
			}
			response := &mailFixtureBody{remaining: 128 << 10}
			client.HTTPClient = &http.Client{Transport: mailFixtureTransport(func(r *http.Request) (*http.Response, error) {
				if r.Method != http.MethodPost || r.URL.Path != "/emails" || r.Header.Get("Authorization") != "Bearer fixture-key" || r.Header.Get("Content-Type") != "application/json" || r.Header.Get("Idempotency-Key") != "fixture-idempotency" {
					t.Fatal("mailer request headers or path changed")
				}
				var payload resendMessage
				if err := json.NewDecoder(r.Body).Decode(&payload); err != nil || payload.From != client.From || len(payload.To) != 1 || payload.To[0] != "recipient@example.invalid" || payload.Subject != "fixture subject" || payload.HTML != "<p>fixture</p>" || payload.Text != "fixture text" {
					t.Fatal("payload mismatch")
				}
				return &http.Response{StatusCode: code, Header: make(http.Header), Body: response}, nil
			})}
			err = client.Send(context.Background(), Message{To: "recipient@example.invalid", Subject: "fixture subject", HTML: "<p>fixture</p>", Text: "fixture text"}, " fixture-idempotency ")
			success := code >= 200 && code < 300
			if (err == nil) != success || !response.closed {
				t.Fatalf("code=%d err=%v closed=%v", code, err, response.closed)
			}
			if success && response.read != 32<<10 {
				t.Fatalf("success response read %d bytes", response.read)
			}
			if !success && (response.read != 0 || strings.Contains(err.Error(), "fixture")) {
				t.Fatalf("provider error not bounded/redacted: %v", err)
			}
		})
	}
}
