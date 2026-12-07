package main

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"strconv"
	"sync"
	"testing"
	"time"

	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestParseFeedCreateReceipt(t *testing.T) {
	payload := struct {
		Text string `json:"text"`
	}{Text: "hello"}
	t.Run("legacy key absent", func(t *testing.T) {
		r := httptest.NewRequest(http.MethodPost, "/api/posts", nil)
		receipt, err := parseFeedCreateReceipt(r, 1, "post", payload)
		if err != nil || receipt != nil {
			t.Fatalf("expected no receipt, got %#v, %v", receipt, err)
		}
	})
	for _, key := range []string{"", "short", "bad,comma", "spaces not allowed", "bad/slash"} {
		t.Run("invalid "+key, func(t *testing.T) {
			r := httptest.NewRequest(http.MethodPost, "/api/posts", nil)
			r.Header.Set("Idempotency-Key", key)
			if _, err := parseFeedCreateReceipt(r, 1, "post", payload); err == nil {
				t.Fatalf("accepted invalid key %q", key)
			}
		})
	}
	r := httptest.NewRequest(http.MethodPost, "/api/posts", nil)
	r.Header.Add("Idempotency-Key", "valid_0123456789abcdef")
	r.Header.Add("Idempotency-Key", "valid_9876543210abcdef")
	if _, err := parseFeedCreateReceipt(r, 1, "post", payload); err == nil {
		t.Fatal("accepted duplicate headers")
	}

	r1 := httptest.NewRequest(http.MethodPost, "/api/posts", nil)
	r1.Header.Set("Idempotency-Key", "valid_0123456789abcdef")
	first, err := parseFeedCreateReceipt(r1, 5, "post", payload)
	if err != nil {
		t.Fatal(err)
	}
	second, err := parseFeedCreateReceipt(r1, 5, "post", payload)
	if err != nil || first.hash != second.hash {
		t.Fatalf("unstable receipt hash: %v", err)
	}
	changed, err := parseFeedCreateReceipt(r1, 5, "post", struct {
		Text string `json:"text"`
	}{Text: "different"})
	if err != nil || changed.hash == first.hash {
		t.Fatalf("payload collision: %v", err)
	}
	otherOperation, err := parseFeedCreateReceipt(r1, 5, "story", payload)
	if err != nil || otherOperation.operation == first.operation {
		t.Fatal("operation not scoped")
	}
	otherUser, err := parseFeedCreateReceipt(r1, 7, "post", payload)
	if err != nil || otherUser.userID == first.userID {
		t.Fatal("user not scoped")
	}
}

func TestFeedCreateReceiptTransactionIntegration(t *testing.T) {
	url := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if url == "" {
		t.Skip("set CHATNET_TEST_DATABASE_URL to an isolated PostgreSQL database")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	name := "feed_receipt_" + strconv.FormatInt(time.Now().UnixNano(), 10)
	var userID int64
	err = db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
		VALUES($1,$2,'test',$2) RETURNING id`, name+"@example.com", name).Scan(&userID)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", userID)

	makeReceipt := func(body string) *feedCreateReceipt {
		t.Helper()
		req := httptest.NewRequest(http.MethodPost, "/api/posts", nil)
		req.Header.Set("Idempotency-Key", "feed_0123456789abcdef_2026")
		receipt, err := parseFeedCreateReceipt(req, userID, "post", struct {
			Content string `json:"content"`
		}{body})
		if err != nil {
			t.Fatal(err)
		}
		return receipt
	}
	first := makeReceipt("original")
	tx, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	id, replay, err := reserveFeedCreateReceipt(ctx, tx, first)
	if err != nil || replay || id != 0 {
		t.Fatalf("unexpected reserve: %d %v %v", id, replay, err)
	}
	var postID int64
	if err := tx.QueryRow(ctx, "INSERT INTO posts(user_id,content) VALUES($1,'original') RETURNING id", userID).Scan(&postID); err != nil {
		t.Fatal(err)
	}
	if err := finalizeFeedCreateReceipt(ctx, tx, first, postID); err != nil {
		t.Fatal(err)
	}
	if err := tx.Commit(ctx); err != nil {
		t.Fatal(err)
	}

	check := func(receipt *feedCreateReceipt, expectConflict bool) {
		t.Helper()
		tx, err := db.Begin(ctx)
		if err != nil {
			t.Fatal(err)
		}
		defer tx.Rollback(ctx)
		id, replay, err := reserveFeedCreateReceipt(ctx, tx, receipt)
		if expectConflict {
			if !errors.Is(err, errFeedReceiptConflict) {
				t.Fatalf("expected conflict, got %v", err)
			}
			return
		}
		if err != nil || !replay || id != postID {
			t.Fatalf("wrong replay: id=%d replay=%v err=%v", id, replay, err)
		}
	}
	check(first, false)
	check(makeReceipt("changed"), true)

	// A failed write that never commits must release the reserved key, so a
	// later retry may safely take ownership of the receipt.
	rollbackReq := httptest.NewRequest(http.MethodPost, "/api/stories", nil)
	rollbackReq.Header.Set("Idempotency-Key", "rollback_0123456789abcdef")
	rollbackKey, err := parseFeedCreateReceipt(rollbackReq, userID, "story", map[string]string{"text": "draft"})
	if err != nil {
		t.Fatal(err)
	}
	failedTx, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	_, replay, err = reserveFeedCreateReceipt(ctx, failedTx, rollbackKey)
	if err != nil || replay {
		t.Fatalf("reserve for rollback failed: %v", err)
	}
	if err := failedTx.Rollback(ctx); err != nil {
		t.Fatal(err)
	}
	retryTx, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer retryTx.Rollback(ctx)
	_, replay, err = reserveFeedCreateReceipt(ctx, retryTx, rollbackKey)
	if err != nil || replay {
		t.Fatalf("rollback left a durable receipt: %v", err)
	}
}

func TestFeedCreateReceiptConcurrentKeyIntegration(t *testing.T) {
	url := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if url == "" {
		t.Skip("set CHATNET_TEST_DATABASE_URL for PostgreSQL concurrency test")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	name := "receipt_race_" + time.Now().UTC().Format("20060102150405.000000000")
	var userID int64
	if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'test',$2) RETURNING id`, name+"@example.com", name).Scan(&userID); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", userID)
	req := httptest.NewRequest(http.MethodPost, "/api/posts", nil)
	req.Header.Set("Idempotency-Key", "concurrent_0123456789abcdef")
	receipt, err := parseFeedCreateReceipt(req, userID, "post", map[string]string{"content": "once"})
	if err != nil {
		t.Fatal(err)
	}
	var wg sync.WaitGroup
	var mu sync.Mutex
	results := make([]int64, 0, 2)
	errorsSeen := make([]error, 0)
	for i := 0; i < 2; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			tx, err := db.Begin(ctx)
			if err != nil {
				mu.Lock()
				errorsSeen = append(errorsSeen, err)
				mu.Unlock()
				return
			}
			defer tx.Rollback(ctx)
			id, replay, err := reserveFeedCreateReceipt(ctx, tx, receipt)
			if err != nil {
				mu.Lock()
				errorsSeen = append(errorsSeen, err)
				mu.Unlock()
				return
			}
			if !replay {
				err = tx.QueryRow(ctx, "INSERT INTO posts(user_id,content) VALUES($1,'once') RETURNING id", userID).Scan(&id)
				if err == nil {
					err = finalizeFeedCreateReceipt(ctx, tx, receipt, id)
				}
				if err == nil {
					err = tx.Commit(ctx)
				}
			}
			mu.Lock()
			if err != nil {
				errorsSeen = append(errorsSeen, err)
			} else {
				results = append(results, id)
			}
			mu.Unlock()
		}()
	}
	wg.Wait()
	if len(errorsSeen) != 0 || len(results) != 2 || results[0] <= 0 || results[0] != results[1] {
		t.Fatalf("concurrent receipt did not serialize: ids=%v errors=%v", results, errorsSeen)
	}
	var total int
	if err := db.QueryRow(ctx, "SELECT COUNT(*) FROM posts WHERE user_id=$1 AND content='once'", userID).Scan(&total); err != nil || total != 1 {
		t.Fatalf("expected exactly one post: count=%d err=%v", total, err)
	}
}
