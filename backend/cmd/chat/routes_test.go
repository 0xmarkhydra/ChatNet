package main

import (
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
)

// Every chat API except health and the signed media/profile asset links needs a
// session; this pins that while handlers move between files.
func TestRoutesRequireSession(t *testing.T) {
	mux := (&server{jwtSecret: "routes-test-secret"}).routes()
	for _, route := range []struct{ method, path string }{
		{http.MethodGet, "/api/push/config"},
		{http.MethodPost, "/api/push/subscription"},
		{http.MethodDelete, "/api/push/subscription"},
		{http.MethodPost, "/api/push/test"},
		{http.MethodPost, "/api/media/presign"},
		{http.MethodPut, "/api/media/relay"},
		{http.MethodGet, "/api/users/1/profile"},
		{http.MethodGet, "/api/profile/note"},
		{http.MethodPost, "/api/profile/note"},
		{http.MethodDelete, "/api/profile/note"},
		{http.MethodGet, "/api/users/1/note"},
		{http.MethodGet, "/api/profile"},
		{http.MethodPut, "/api/profile"},
		{http.MethodPut, "/api/profile/media"},
		{http.MethodGet, "/api/users/search"},
		{http.MethodGet, "/api/users/suggestions"},
		{http.MethodPost, "/api/users/nearby"},
		{http.MethodDelete, "/api/users/nearby"},
		{http.MethodGet, "/api/friends"},
		{http.MethodGet, "/api/v1/entities/friends"},
		{http.MethodGet, "/api/contacts/1/common-groups"},
		{http.MethodPost, "/api/chat/stickers/create"},
		{http.MethodGet, "/api/chat/quick-replies"},
		{http.MethodPut, "/api/chat/quick-replies/1"},
		{http.MethodDelete, "/api/chat/quick-replies/1"},
		{http.MethodGet, "/api/contacts"},
		{http.MethodPut, "/api/contacts/1"},
		{http.MethodGet, "/api/friends/requests"},
		{http.MethodGet, "/api/v1/entities/friends/requests"},
		{http.MethodPost, "/api/friends/1"},
		{http.MethodPost, "/api/friends/1/accept"},
		{http.MethodDelete, "/api/friends/1"},
		{http.MethodGet, "/api/privacy"},
		{http.MethodPut, "/api/privacy"},
		{http.MethodGet, "/api/users/blocked"},
		{http.MethodPost, "/api/users/1/block"},
		{http.MethodDelete, "/api/users/1/block"},
		{http.MethodPost, "/api/users/1/report"},
		{http.MethodGet, "/api/preferences"},
		{http.MethodPut, "/api/preferences"},
		{http.MethodGet, "/api/preferences/translation"},
		{http.MethodPut, "/api/preferences/translation"},
		{http.MethodGet, "/api/conversation-categories"},
		{http.MethodPost, "/api/conversation-categories"},
		{http.MethodPut, "/api/conversation-categories/1"},
		{http.MethodDelete, "/api/conversation-categories/1"},
		{http.MethodPut, "/api/conversations/1/category"},
		{http.MethodGet, "/api/link-preview"},
		{http.MethodGet, "/api/conversations"},
		{http.MethodPut, "/api/conversations/1/pin"},
		{http.MethodDelete, "/api/conversations/1/pin"},
		{http.MethodGet, "/api/conversations/1/pins"},
		{http.MethodGet, "/api/chat/search"},
		{http.MethodGet, "/api/conversations/unread"},
		{http.MethodGet, "/api/conversations/memberships"},
		{http.MethodPost, "/api/conversations/direct"},
		{http.MethodPost, "/api/conversations/groups"},
		{http.MethodGet, "/api/groups/joined"},
		{http.MethodGet, "/api/groups/public"},
		{http.MethodPost, "/api/groups/1/join"},
		{http.MethodGet, "/api/conversations/1/community"},
		{http.MethodPatch, "/api/conversations/1/community"},
		{http.MethodGet, "/api/conversations/1/notification-settings"},
		{http.MethodPut, "/api/conversations/1/notification-settings"},
		{http.MethodGet, "/api/conversations/1/avatar"},
		{http.MethodPut, "/api/conversations/1/avatar"},
		{http.MethodGet, "/api/conversations/1/channels"},
		{http.MethodPost, "/api/conversations/1/channel-read"},
		{http.MethodPost, "/api/conversations/1/channels"},
		{http.MethodPatch, "/api/conversations/1/channels/1"},
		{http.MethodDelete, "/api/conversations/1/channels/1"},
		{http.MethodGet, "/api/conversations/1/channels/1/notifications"},
		{http.MethodPut, "/api/conversations/1/channels/1/notifications"},
		{http.MethodGet, "/api/conversations/1/channels/1/avatar"},
		{http.MethodPut, "/api/conversations/1/channels/1/avatar"},
		{http.MethodGet, "/api/conversations/1/activities"},
		{http.MethodPost, "/api/conversations/1/activities"},
		{http.MethodPost, "/api/conversations/1/activities/1/vote"},
		{http.MethodPut, "/api/conversations/1/activities/1/pin"},
		{http.MethodDelete, "/api/conversations/1/activities/1/pin"},
		{http.MethodGet, "/api/conversations/1/e2ee/status"},
		{http.MethodGet, "/api/conversations/1/e2ee/events"},
		{http.MethodGet, "/api/conversations/1/e2ee/consents"},
		{http.MethodPost, "/api/conversations/1/e2ee/consents"},
		{http.MethodPost, "/api/conversations/1/e2ee/bootstrap"},
		{http.MethodPost, "/api/conversations/1/e2ee/events"},
		{http.MethodGet, "/api/conversations/1/messages"},
		{http.MethodDelete, "/api/conversations/1/history"},
		{http.MethodGet, "/api/conversations/1/shared"},
		{http.MethodPost, "/api/conversations/1/messages"},
		{http.MethodPatch, "/api/messages/1"},
		{http.MethodDelete, "/api/messages/1"},
		{http.MethodPost, "/api/messages/1/reactions"},
		{http.MethodGet, "/api/messages/1/reactions"},
		{http.MethodPut, "/api/messages/1/pin"},
		{http.MethodDelete, "/api/messages/1/pin"},
		{http.MethodPut, "/api/conversations/1/wallpaper"},
		{http.MethodPut, "/api/conversations/1/read-state"},
		{http.MethodPost, "/api/conversations/1/read"},
		{http.MethodPatch, "/api/conversations/1"},
		{http.MethodGet, "/api/conversations/1/members"},
		{http.MethodPost, "/api/conversations/1/members"},
		{http.MethodPatch, "/api/conversations/1/members/1"},
		{http.MethodDelete, "/api/conversations/1/members/1"},
		{http.MethodGet, "/api/conversations/1/group-settings"},
		{http.MethodPatch, "/api/conversations/1/group-settings"},
		{http.MethodPost, "/api/conversations/1/invites"},
		{http.MethodGet, "/api/conversations/1/invites"},
		{http.MethodDelete, "/api/conversations/1/invites/1"},
		{http.MethodGet, "/api/group-invites/1"},
		{http.MethodPost, "/api/group-invites/1/join"},
		{http.MethodGet, "/api/conversations/1/join-requests"},
		{http.MethodPost, "/api/conversations/1/join-requests/1"},
		{http.MethodGet, "/api/conversations/1/admin-audit"},
		{http.MethodGet, "/api/events"},
	} {
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, httptest.NewRequest(route.method, route.path, nil))
		if rec.Code != http.StatusUnauthorized {
			t.Errorf("%s %s without a session = %d, want 401", route.method, route.path, rec.Code)
		}
	}
}

// The service panics at startup when two patterns overlap, and tests that build
// their own small mux cannot see that. Register every pattern on one mux.
func TestChatRoutesDoNotConflict(t *testing.T) {
	files, err := filepath.Glob("*.go")
	if err != nil {
		t.Fatal(err)
	}
	route := regexp.MustCompile(`mux\.Handle(?:Func)?\("([^"]+)"`)
	mux := http.NewServeMux()
	count := 0
	for _, file := range files {
		if strings.HasSuffix(file, "_test.go") {
			continue
		}
		source, err := os.ReadFile(file)
		if err != nil {
			t.Fatal(err)
		}
		for _, match := range route.FindAllSubmatch(source, -1) {
			pattern := string(match[1])
			count++
			func() {
				defer func() {
					if problem := recover(); problem != nil {
						t.Errorf("%s: %v", file, problem)
					}
				}()
				mux.HandleFunc(pattern, func(http.ResponseWriter, *http.Request) {})
			}()
		}
	}
	if count == 0 {
		t.Fatal("no routes found")
	}
}
