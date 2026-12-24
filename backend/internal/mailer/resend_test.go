package mailer

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

type failingTransport struct{}

func (failingTransport) RoundTrip(*http.Request) (*http.Response, error) {
	return nil, errors.New("secret transport detail")
}

func TestSendRedactsProviderErrors(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusForbidden)
		_, _ = w.Write([]byte("secret provider detail user@example.com"))
	}))
	defer server.Close()

	client := &Client{APIKey: "secret", From: "sender@example.com", APIBaseURL: server.URL}
	message := Message{To: "user@example.com", Subject: "verification"}
	err := client.Send(context.Background(), message, "")
	if err == nil || !strings.Contains(err.Error(), "403") || strings.Contains(err.Error(), "secret") || strings.Contains(err.Error(), "@") {
		t.Fatalf("unexpected provider error: %v", err)
	}

	client.HTTPClient = &http.Client{Transport: failingTransport{}}
	err = client.Send(context.Background(), message, "")
	if err == nil || strings.Contains(err.Error(), "secret") {
		t.Fatalf("unexpected transport error: %v", err)
	}

	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	if err := client.Send(ctx, message, ""); !errors.Is(err, context.Canceled) {
		t.Fatalf("expected cancellation, got %v", err)
	}
}
