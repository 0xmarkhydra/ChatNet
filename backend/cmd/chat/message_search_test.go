package main

import (
	"encoding/json"
	"fmt"
	"net/http/httptest"
	"net/url"
	"strconv"
	"strings"
	"testing"
	"time"
)

func TestSearchDateBoundsUsesBrowserLocalDay(t *testing.T) {
	from, err := time.Parse("2006-01-02", "2026-10-28")
	if err != nil {
		t.Fatal(err)
	}
	start, end := searchDateBounds(&from, &from, -420) // UTC+07:00 (Vietnam)
	wantStart := time.Date(2026, 10, 27, 17, 0, 0, 0, time.UTC)
	wantEnd := time.Date(2026, 10, 28, 17, 0, 0, 0, time.UTC)
	if !start.Equal(wantStart) || !end.Equal(wantEnd) {
		t.Fatalf("bounds = [%s, %s), want [%s, %s)", start, end, wantStart, wantEnd)
	}
	start, end = searchDateBounds(nil, nil, -420)
	if !start.IsZero() || !end.IsZero() {
		t.Fatalf("empty filters should have no bounds")
	}
}

func TestMessageLiteralSearchVisibilityIntegration(t *testing.T) {
	for _, private := range []bool{false, true} {
		t.Run(fmt.Sprintf("private=%t", private), func(t *testing.T) {
			f := newReceiptHistoryFixture(t, 8, 12, private)
			exec := func(q string, args ...any) {
				t.Helper()
				if _, e := f.db.Exec(f.ctx, q, args...); e != nil {
					t.Fatal(e)
				}
			}
			needle := `Nguyễn [x]%_\ 🙂`
			ids := f.messages
			// Matching rows include visibility failures, so the expected IDs do not depend on SQL.
			exec(`UPDATE messages SET text=$2,created_at='2026-01-05T12:00:00Z' WHERE conversation_id=$1`, f.room, needle)
			exec(`UPDATE conversation_members SET cleared_through_message_id=$3 WHERE conversation_id=$1 AND user_id=$2`, f.room, f.viewer, ids[1])
			exec(`UPDATE messages SET deleted_at=now() WHERE id=$1`, ids[2])
			exec(`UPDATE messages SET expires_at=now()-interval '1 day' WHERE id=$1`, ids[3])
			exec(`UPDATE messages SET text='Nguyễn Xay 🙂' WHERE id=$1`, ids[4])
			exec(`UPDATE messages SET created_at='2026-01-06T00:00:00Z' WHERE id=$1`, ids[5])
			exec(`UPDATE messages SET text=$2 WHERE id=$1`, ids[11], strings.Repeat("à", 200))
			var channel any
			if private {
				channel = f.channel
			}
			exec(`INSERT INTO messages(conversation_id,channel_id,user_id,text) VALUES($1,$2,$3,$5),($1,$2,$4,$5)`, f.room, channel, f.ids[2], f.ids[3], needle)
			// Matching text in another channel must never be included.
			var other int64
			if e := f.db.QueryRow(f.ctx, `INSERT INTO group_channels(conversation_id,name,created_by) VALUES($1,'other search fixture',$2) RETURNING id`, f.room, f.ids[0]).Scan(&other); e != nil {
				t.Fatal(e)
			}
			exec(`INSERT INTO messages(conversation_id,channel_id,user_id,text) VALUES($1,$2,$3,$4)`, f.room, other, f.ids[0], needle)
			request := func(params url.Values, status int) []message {
				t.Helper()
				params.Set("channelId", strconv.FormatInt(f.channel, 10))
				r := httptest.NewRequest("GET", fmt.Sprintf("/api/conversations/%d/messages?%s", f.room, params.Encode()), nil)
				r.SetPathValue("id", strconv.FormatInt(f.room, 10))
				r.Header.Set("Authorization", "Bearer "+f.token)
				w := httptest.NewRecorder()
				f.handler.ServeHTTP(w, r)
				if w.Code != status {
					t.Fatalf("status=%d want=%d %s", w.Code, status, w.Body.String())
				}
				if status != 200 {
					return nil
				}
				var got []message
				if e := json.Unmarshal(w.Body.Bytes(), &got); e != nil {
					t.Fatal(e)
				}
				return got
			}
			check := func(params url.Values, want ...int64) {
				t.Helper()
				got := request(params, 200)
				if len(got) != len(want) {
					t.Fatalf("got %d want %d (%s)", len(got), len(want), params.Encode())
				}
				for i, m := range got {
					if m.ID != want[i] {
						t.Fatalf("message %d got=%d want=%d", i, m.ID, want[i])
					}
				}
			}
			query := `NGUYEN [x]%_\ 🙂`
			check(url.Values{"search": {query}}, ids[5:11]...)
			check(url.Values{"search": {query}, "limit": {"2"}}, ids[9:11]...)
			check(url.Values{"search": {query}, "before": {strconv.FormatInt(ids[9], 10)}}, ids[5:9]...)
			check(url.Values{"search": {query}, "after": {strconv.FormatInt(ids[7], 10)}}, ids[8:11]...)
			check(url.Values{"search": {query}, "from": {"2026-01-05"}, "to": {"2026-01-05"}}, ids[6:11]...)
			var sender string
			if e := f.db.QueryRow(f.ctx, "SELECT username FROM users WHERE id=$1", f.senders[ids[6]]).Scan(&sender); e != nil {
				t.Fatal(e)
			}
			var expected []int64
			for _, id := range ids[5:11] {
				if f.senders[id] == f.senders[ids[6]] {
					expected = append(expected, id)
				}
			}
			check(url.Values{"search": {query}, "sender": {sender}}, expected...)
			check(url.Values{"search": {strings.Repeat("a", 200)}}, ids[11])
			request(url.Values{"search": {strings.Repeat("a", 201)}}, 400)
		})
	}
}
