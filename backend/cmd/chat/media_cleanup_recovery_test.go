package main

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"chatnet/internal/database"
	"chatnet/internal/objectstore"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestOrphanChatMediaRecoveryIntegration(t *testing.T) {
	if testing.Short() || strings.TrimSpace(os.Getenv("CHATNET_P008_LOCAL_E2E")) != "1" {
		t.Skip("P0-08 local integration fixture required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	cfg := requireDisposableChatDB(t, "CHATNET_TEST_DATABASE_URL")
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	user, _, messageID, _ := attachmentBatchFixture(t, db)
	const bucket = "orphan-recovery-fixture"
	base := fmt.Sprintf("chatnet/chat/%d/recovery/", user)
	first, second, referenced := base+"first.txt", base+"second.txt", base+"referenced.txt"
	young, future, unknown := base+"young.txt", base+"future.txt", base+"unknown.txt"
	other := fmt.Sprintf("chatnet/feed/%d/recovery/foreign.txt", user)
	ref := "s3://" + bucket + "/" + referenced
	attachmentID := createP008Attachment(t, ctx, db, messageID, ref)
	now := time.Now().UTC()
	old := now.Add(-9 * 24 * time.Hour).Format(time.RFC3339)
	objects := map[string]string{
		first: old, second: old, referenced: old, other: old,
		young: now.Add(-time.Hour).Format(time.RFC3339), future: now.Add(time.Hour).Format(time.RFC3339), unknown: "",
	}
	pages := [][]string{{first, referenced, young, future, unknown, other}, {second}}
	const next = "page/2+"
	var mu sync.Mutex
	var calls []string
	listFault, deleteFault := true, true
	mock := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		mu.Lock()
		defer mu.Unlock()
		q := r.URL.Query()
		if q.Get("X-Amz-Signature") == "" {
			t.Error("unsigned fixture storage request")
			w.WriteHeader(http.StatusForbidden)
			return
		}
		switch r.Method {
		case http.MethodGet:
			token := q.Get("continuation-token")
			calls = append(calls, "list:"+token)
			if strings.TrimSuffix(r.URL.Path, "/") != "/"+bucket || q.Get("list-type") != "2" || q.Get("prefix") != "chatnet/chat/" || q.Get("max-keys") != "300" || (token != "" && token != next) {
				t.Error("unexpected fixture list request")
				w.WriteHeader(http.StatusBadRequest)
				return
			}
			if listFault {
				w.WriteHeader(http.StatusServiceUnavailable)
				return
			}
			page := 0
			if token == next {
				page = 1
			}
			w.Header().Set("Content-Type", "application/xml")
			fmt.Fprint(w, "<ListBucketResult>")
			for _, key := range pages[page] {
				if stamp, ok := objects[key]; ok {
					fmt.Fprintf(w, "<Contents><Key>%s</Key>", key)
					if stamp != "" {
						fmt.Fprintf(w, "<LastModified>%s</LastModified>", stamp)
					}
					fmt.Fprint(w, "</Contents>")
				}
			}
			// Repeat the continuation token on the second page: never loop indefinitely.
			fmt.Fprintf(w, "<NextContinuationToken>%s</NextContinuationToken></ListBucketResult>", next)
		case http.MethodDelete:
			key := strings.TrimPrefix(r.URL.Path, "/"+bucket+"/")
			calls = append(calls, "delete:"+key)
			if key != first && key != second {
				t.Errorf("unexpected deletion of protected fixture object %q", key)
				w.WriteHeader(http.StatusForbidden)
				return
			}
			if _, ok := objects[key]; !ok {
				t.Error("duplicate deletion of absent fixture object")
				w.WriteHeader(http.StatusNotFound)
				return
			}
			if key == first && deleteFault {
				w.WriteHeader(http.StatusServiceUnavailable)
				return
			}
			delete(objects, key)
			w.WriteHeader(http.StatusNoContent)
		default:
			t.Error("unexpected fixture storage method")
			w.WriteHeader(http.StatusMethodNotAllowed)
		}
	}))
	defer mock.Close()
	t.Setenv("S3_ENDPOINT", mock.URL)
	t.Setenv("S3_BUCKET", bucket)
	t.Setenv("S3_REGION", "us-east-1")
	t.Setenv("S3_ACCESS_KEY_ID", "fixture-access")
	t.Setenv("S3_SECRET_ACCESS_KEY", "fixture-secret")
	t.Setenv("S3_FORCE_PATH_STYLE", "true")
	s := &server{db: db, storage: objectstore.NewFromEnv()}
	check := func(wantCalls []string, firstPresent, secondPresent bool) {
		t.Helper()
		mu.Lock()
		defer mu.Unlock()
		if !slices.Equal(calls, wantCalls) {
			t.Fatalf("storage calls=%v want %v", calls, wantCalls)
		}
		calls = nil
		_, gotFirst := objects[first]
		_, gotSecond := objects[second]
		if gotFirst != firstPresent || gotSecond != secondPresent {
			t.Fatal("orphan object presence mismatch")
		}
		for _, key := range []string{referenced, young, future, unknown, other} {
			if _, ok := objects[key]; !ok {
				t.Fatal("protected object was removed", key)
			}
		}
	}

	t.Setenv("MEDIA_ORPHAN_CLEANUP_ENABLED", "false")
	disabled, stopDisabled := context.WithTimeout(ctx, 2*time.Second)
	s.cleanupOrphanChatMedia(disabled)
	disabledErr := disabled.Err()
	stopDisabled()
	if disabledErr != nil {
		t.Fatal("disabled cleanup did not return immediately")
	}
	check(nil, true, true)

	// A storage listing error must end the sweep before any mutation.
	s.sweepOrphanChatMedia(ctx)
	check([]string{"list:"}, true, true)
	mu.Lock()
	listFault = false
	mu.Unlock()

	// Close only a separate serving pool, leaving fixture data and cleanup healthy.
	closed, err := pgxpool.NewWithConfig(ctx, cfg.Copy())
	if err != nil {
		t.Fatal(err)
	}
	if err = closed.Ping(ctx); err != nil {
		closed.Close()
		t.Fatal(err)
	}
	closed.Close()
	s.db = closed
	s.sweepOrphanChatMedia(ctx)
	check([]string{"list:"}, true, true)

	// Recovery: a failed delete leaves the object intact, but the next page
	// still removes an eligible orphan. Referenced/young/foreign objects remain.
	s.db = db
	s.sweepOrphanChatMedia(ctx)
	check([]string{"list:", "delete:" + first, "list:" + next, "delete:" + second}, true, false)
	mu.Lock()
	deleteFault = false
	mu.Unlock()

	// The next sweep sees only the remaining orphan and retries it once.
	s.sweepOrphanChatMedia(ctx)
	check([]string{"list:", "delete:" + first, "list:" + next}, false, false)
	s.sweepOrphanChatMedia(ctx)
	check([]string{"list:", "list:" + next}, false, false)
	var count int
	if err = db.QueryRow(ctx, "SELECT count(*) FROM message_attachments WHERE id=$1 AND message_id=$2 AND storage_ref=$3", attachmentID, messageID, ref).Scan(&count); err != nil || count != 1 {
		t.Fatal("referenced attachment changed", count, err)
	}
	t.Log("list/DB failures produced no deletes; stale orphans retried across bounded pages; five protected objects retained")
}
