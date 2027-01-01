package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/httpx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestBatchEntityUsersValidation(t *testing.T) {
	s := &server{}
	handler := httpx.RequestID(authx.Middleware("batch-test", http.HandlerFunc(s.batchEntityUsers)))
	token, err := authx.Sign("batch-test", 1, "viewer", "Viewer")
	if err != nil {
		t.Fatal(err)
	}
	for _, body := range []string{`{}`, `{"ids":[]}`, `{"ids":[0]}`, `{"ids":[9007199254740992]}`, `{"ids":[1],"extra":true}`, `{"ids":[1]} {}`, `{"ids":[` + strings.Repeat("1,", maxEntityUserBatch) + `1]}`} {
		r := httptest.NewRequest(http.MethodPost, "/api/v1/entities/users/batch", strings.NewReader(body))
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, r)
		if w.Code != http.StatusBadRequest {
			t.Fatalf("%s: got %d", body, w.Code)
		}
		var failure map[string]string
		if json.Unmarshal(w.Body.Bytes(), &failure) != nil || failure["code"] != "INVALID_REQUEST" ||
			failure["requestId"] == "" || failure["requestId"] != w.Header().Get("X-Request-ID") || failure["error"] == "" {
			t.Fatalf("invalid error envelope: %s", w.Body.String())
		}
	}
	w := httptest.NewRecorder()
	handler.ServeHTTP(w, httptest.NewRequest(http.MethodPost, "/api/v1/entities/users/batch", strings.NewReader(`{"ids":[1]}`)))
	if w.Code != http.StatusUnauthorized {
		t.Fatalf("unauthenticated: got %d", w.Code)
	}
}

func TestBatchEntityUsersIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("disposable PostgreSQL database required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil || cfg.ConnConfig.Host != "127.0.0.1" || cfg.ConnConfig.Database != "test_d" {
		t.Fatal("batch test requires local test_d")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	var ids [4]int64
	for i := range ids {
		name := fmt.Sprintf("batch_%s_%d", uuid.NewString()[:8], i)
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'secret',$2) RETURNING id`, name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
	}
	if _, err := db.Exec(ctx, `INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2),($3,$1)`, ids[0], ids[2], ids[3]); err != nil {
		t.Fatal(err)
	}
	token, err := authx.Sign("batch-test", ids[0], "viewer", "Viewer")
	if err != nil {
		t.Fatal(err)
	}
	s := &server{db: db}
	handler := authx.Middleware("batch-test", http.HandlerFunc(s.batchEntityUsers))
	body := fmt.Sprintf(`{"ids":[%d,%d,%d,%d,%d,9007199254740991]}`, ids[0], ids[1], ids[1], ids[2], ids[3])
	r := httptest.NewRequest(http.MethodPost, "/api/v1/entities/users/batch", strings.NewReader(body))
	r.Header.Set("Authorization", "Bearer "+token)
	w := httptest.NewRecorder()
	handler.ServeHTTP(w, r)
	var result struct {
		Schema string                           `json:"schema"`
		Object map[string]map[string]entityUser `json:"object"`
	}
	if w.Code != http.StatusOK || json.Unmarshal(w.Body.Bytes(), &result) != nil || result.Schema != "chatnet.entities.v1" {
		t.Fatalf("unexpected response: %d %s", w.Code, w.Body.String())
	}
	users := result.Object["user"]
	if len(users) != 2 || users[fmt.Sprint(ids[0])].Version < 1 || users[fmt.Sprint(ids[1])].Version < 1 || strings.Contains(w.Body.String(), "secret") || strings.Contains(w.Body.String(), "@example.invalid") {
		t.Fatalf("unexpected user projection: %s", w.Body.String())
	}
}
