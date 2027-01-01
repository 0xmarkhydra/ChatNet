package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/authx"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

func assertContactReplayUnacknowledged(t *testing.T, ctx context.Context, s *server, owner, revision int64) {
	t.Helper()
	var w bytes.Buffer
	frame := realtimeFrame{id: "1-0", payload: fmt.Sprintf("{\"type\":\"contact.changed\",\"revision\":%d}", revision)}
	err := writeReplayFrame(&w, frame, func(payload string) (string, bool, error) {
		return s.renderRealtimeChecked(ctx, payload, &authx.Claims{UserID: owner})
	})
	if err == nil || w.Len() != 0 {
		t.Fatal("temporary lookup failure must leave the durable contact frame unacknowledged")
	}
}

func TestContactReplayClosedPool(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	// No connection is opened: this lazy pool is deliberately closed first.
	cfg, err := pgxpool.ParseConfig("postgres://fixture@127.0.0.1:1/test_fixture?sslmode=disable")
	if err != nil {
		t.Fatal(err)
	}
	cfg.MinConns = 0
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	db.Close()
	assertContactReplayUnacknowledged(t, ctx, &server{db: db}, 1, 3)
}

type contactReplayReadFault struct{ mode atomic.Int32 }

func (f *contactReplayReadFault) TraceQueryStart(ctx context.Context, _ *pgx.Conn, d pgx.TraceQueryStartData) context.Context {
	head := strings.Contains(d.SQL, "FROM contact_sync_heads") && f.mode.CompareAndSwap(1, 0)
	delta := strings.Contains(d.SQL, "FROM contact_sync_changes") && f.mode.CompareAndSwap(2, 0)
	if head || delta {
		c, cancel := context.WithCancel(ctx)
		cancel()
		return c
	}
	return ctx
}

func (*contactReplayReadFault) TraceQueryEnd(context.Context, *pgx.Conn, pgx.TraceQueryEndData) {}

func TestContactReplayTemporaryReadIntegration(t *testing.T) {
	fault := &contactReplayReadFault{}
	db := newChatVolumeFixturePool(t, fault)
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	var users [2]int64
	for i, name := range []string{"contact_replay_owner", "contact_replay_peer"} {
		if err := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := db.Exec(ctx, "INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')", users[0], users[1]); err != nil {
		t.Fatal(err)
	}
	var revision int64
	if err := db.QueryRow(ctx, "SELECT revision FROM contact_sync_heads WHERE owner_id=$1", users[0]).Scan(&revision); err != nil || revision < 1 {
		t.Fatal("fixture contact revision unavailable")
	}
	s := &server{db: db}
	assertFrame := func(t *testing.T, requested int64, kind string) {
		t.Helper()
		payload := fmt.Sprintf("{\"type\":\"contact.changed\",\"revision\":%d}", requested)
		rendered, visible, err := s.renderRealtimeChecked(ctx, payload, &authx.Claims{UserID: users[0]})
		var frame struct {
			Type     string
			Revision int64
			Entities json.RawMessage
		}
		if err != nil || !visible || json.Unmarshal([]byte(rendered), &frame) != nil || frame.Type != kind || frame.Revision != revision {
			t.Fatal("unexpected contact replay frame")
		}
		if kind == "contacts.changed" && len(frame.Entities) == 0 {
			t.Fatal("missing current contact delta")
		}
	}
	assertFrame(t, revision, "contacts.changed")
	assertFrame(t, revision-1, "contacts.resync")
	for _, tc := range []struct {
		name string
		mode int32
	}{
		{"head", 1},
		{"delta", 2},
	} {
		t.Run(tc.name, func(t *testing.T) {
			fault.mode.Store(tc.mode)
			assertContactReplayUnacknowledged(t, ctx, s, users[0], revision)
			if fault.mode.Load() != 0 {
				t.Fatal("expected fixture read interruption")
			}
			assertFrame(t, revision, "contacts.changed")
		})
	}
}
