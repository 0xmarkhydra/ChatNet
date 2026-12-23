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
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestSafetyAlertInboxIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	var ids [3]int64
	var tokens [3]string
	exec := func(q string, a ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, a...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("safety_inbox_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign("safety-inbox", ids[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES($1,$2,$1,'accepted')", ids[0], ids[1])
	exec("INSERT INTO trusted_contacts(owner_id,contact_id,friend_low,friend_high,requested_safety,requested_location,status,receive_safety,receive_location,accepted_at) VALUES($1,$2,$1,$2,TRUE,TRUE,'accepted',TRUE,TRUE,NOW())", ids[0], ids[1])
	var alert, notice int64
	if err = db.QueryRow(ctx, "INSERT INTO safety_alerts(sender_id,client_id,fingerprint,kind,latitude,longitude) VALUES($1,'fixture',repeat('0',64),'help',12.3456,45.6789) RETURNING id", ids[0]).Scan(&alert); err != nil {
		t.Fatal(err)
	}
	if err = db.QueryRow(ctx, "INSERT INTO safety_alert_recipients(alert_id,user_id,trusted_version,location_granted) SELECT $1,contact_id,version,TRUE FROM trusted_contacts WHERE owner_id=$2 RETURNING id", alert, ids[0]).Scan(&notice); err != nil {
		t.Fatal(err)
	}
	s := &server{db: db}
	mux := http.NewServeMux()
	mux.Handle("GET /api/feed/mentions", authx.Middleware("safety-inbox", http.HandlerFunc(s.listPostMentions)))
	for _, action := range []string{"read", "unread", "hide"} {
		mux.Handle("POST /api/feed/mentions/{id}/"+action, authx.Middleware("safety-inbox", http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { s.updateNotificationState(w, r, action, false) })))
	}
	call := func(i int, method, path string, code int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, nil)
		r.Header.Set("Authorization", "Bearer "+tokens[i])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != code {
			t.Fatalf("%s %d want %d %s", path, w.Code, code, w.Body.String())
		}
		return w.Body.Bytes()
	}
	list := func(i int) []postMention {
		t.Helper()
		raw := call(i, "GET", "/api/feed/mentions", 200)
		if strings.Contains(string(raw), "12.3456") || strings.Contains(string(raw), "coordinates") {
			t.Fatal("location leaked in inbox")
		}
		var x []postMention
		if e := json.Unmarshal(raw, &x); e != nil {
			t.Fatal(e)
		}
		return x
	}
	x := list(1)
	if len(x) != 1 || x[0].Kind != "safety_help" || x[0].SafetyAlertID != alert {
		t.Fatal(x)
	}
	if len(list(0)) != 0 || len(list(2)) != 0 {
		t.Fatal("inbox leak")
	}
	path := fmt.Sprintf("/api/feed/mentions/%d", notice)
	call(2, "POST", path+"/read", 404)
	call(1, "POST", path+"/read", 204)
	if list(1)[0].ReadAt == nil {
		t.Fatal("not read")
	}
	call(1, "POST", path+"/unread", 204)
	if list(1)[0].ReadAt != nil {
		t.Fatal("not unread")
	}
	call(1, "POST", path+"/hide", 204)
	if len(list(1)) != 0 {
		t.Fatal("not hidden")
	}
	exec("UPDATE safety_alert_recipients SET dismissed_at=NULL WHERE id=$1", notice)
	exec("DELETE FROM trusted_contacts WHERE owner_id=$1 AND contact_id=$2", ids[0], ids[1])
	if len(list(1)) != 0 {
		t.Fatal("revoked notification")
	}
	call(1, "POST", path+"/read", 404)
}
