package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

type appleMock func(*http.Request) (*http.Response, error)

func (f appleMock) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

func TestTestFlightInvite(t *testing.T) {
	t.Setenv("TESTFLIGHT_PRIVATE_KEY", "")
	for body, want := range map[string]int{
		`{"email":"missing@"}`:                      400,
		`{"email":"a@example.com","group":"other"}`: 400,
		`{"email":"a@example.com"}`:                 503,
	} {
		rec := httptest.NewRecorder()
		(&server{}).inviteTester(rec, httptest.NewRequest("POST", "/api/auth/testflight", strings.NewReader(body)))
		if rec.Code != want {
			t.Fatalf("status %d, want %d", rec.Code, want)
		}
	}
	for _, code := range []int{201, 403, 409, 429, 503} {
		status, err := postBetaTester(httptest.NewRequest("POST", "/", nil), "a@example.com", "sample", appleMock(func(r *http.Request) (*http.Response, error) {
			var body struct {
				Data struct {
					Type          string
					Attributes    struct{ Email string }
					Relationships struct {
						BetaGroups struct{ Data []struct{ ID, Type string } }
					}
				}
			}
			if r.URL.String() != "https://api.appstoreconnect.apple.com/v1/betaTesters" || r.Method != "POST" || r.Header.Get("Authorization") != "Bearer sample" || json.NewDecoder(r.Body).Decode(&body) != nil {
				t.Fatal("unexpected Apple request")
			}
			groups := body.Data.Relationships.BetaGroups.Data
			if body.Data.Type != "betaTesters" || body.Data.Attributes.Email != "a@example.com" || len(groups) != 1 || groups[0].ID != publicBetaGroup || groups[0].Type != "betaGroups" {
				t.Fatal("wrong tester or group")
			}
			return &http.Response{StatusCode: code, Body: http.NoBody}, nil
		}))
		if err != nil || status != code {
			t.Fatal(status, err)
		}
	}
}
