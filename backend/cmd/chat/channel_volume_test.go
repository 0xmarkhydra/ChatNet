package main

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"sort"
	"testing"
	"time"

	"chatnet/internal/authx"
)

type channelVolumeModel struct {
	unread       int64
	latestID     int64
	latestSender int64
}

func channelVolumeExpected(f *unreadVolumeFixture) map[int64]channelVolumeModel {
	want := map[int64]channelVolumeModel{}
	for ch, visible := range f.visible {
		if visible {
			want[ch] = channelVolumeModel{}
		}
	}
	for _, m := range f.messages {
		v, ok := want[m.channel]
		if !ok || m.expired || f.blocked[m.sender] || m.id <= f.cleared {
			continue
		}
		if v.latestID < m.id {
			v.latestID = m.id
			v.latestSender = m.sender
		}
		read, ok := f.cursors[m.channel]
		if !ok {
			read = f.lastRead
		}
		if m.sender != f.viewer && m.id > read {
			v.unread++
		}
		want[m.channel] = v
	}
	return want
}

func channelVolumeFetch(f *unreadVolumeFixture) *httptest.ResponseRecorder {
	s := &server{db: f.db, redis: f.rdb}
	req := httptest.NewRequest("GET", fmt.Sprintf("/api/conversations/%d/channels", f.room), nil)
	req.SetPathValue("id", fmt.Sprint(f.room))
	req.Header.Set("Authorization", "Bearer "+f.token)
	w := httptest.NewRecorder()
	authx.Middleware("unread-volume-fixture", http.HandlerFunc(s.listGroupChannels)).ServeHTTP(w, req)
	return w
}

func channelVolumeCheck(t testing.TB, f *unreadVolumeFixture, w *httptest.ResponseRecorder, muted int64) {
	t.Helper()
	want := channelVolumeExpected(f)
	var got []groupChannel
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &got) != nil || len(got) != len(want) {
		t.Fatalf("channel list status=%d count=%d want=%d", w.Code, len(got), len(want))
	}
	private := map[int64]bool{}
	for i, id := range f.channels {
		private[id] = i%2 == 1
	}
	var prev int64 = -1
	for _, ch := range got {
		v, ok := want[ch.ID]
		if !ok || ch.ID <= prev || ch.ConversationID != f.room || ch.UnreadCount != v.unread || ch.LastMessageSenderID != v.latestSender {
			t.Fatalf("unexpected channel %d", ch.ID)
		}
		prev = ch.ID
		if v.latestID == 0 {
			if ch.LastMessage != "" || ch.LastMessageAt != nil || ch.LastMessageSender != "" {
				t.Fatal("empty channel preview")
			}
		} else if ch.LastMessage != "fixture" || ch.LastMessageAt == nil || ch.LastMessageSender == "" {
			t.Fatal("latest channel preview mismatch")
		}
		if ch.Muted != (ch.ID == muted) {
			t.Fatal("channel mute mismatch")
		}
		if ch.Private != private[ch.ID] || ch.OwnerAlwaysVisible != private[ch.ID] {
			t.Fatal("channel privacy flags changed")
		}

	}
	if w.Header().Get("Cache-Control") != "no-store" {
		t.Fatal("channel badge must not be cached")
	}
}

func TestChannelVolumeVisibilityIntegration(t *testing.T) {
	f := newUnreadVolumeFixture(t, 12, 300)
	channelVolumeCheck(t, f, channelVolumeFetch(f), -1)
	muted := f.channels[2]
	if _, err := f.db.Exec(f.ctx, "INSERT INTO group_channel_notification_preferences(conversation_id,user_id,channel_id,muted) VALUES($1,$2,$3,true)", f.room, f.viewer, muted); err != nil {
		t.Fatal(err)
	}
	channelVolumeCheck(t, f, channelVolumeFetch(f), muted)
	if _, err := f.db.Exec(f.ctx, "DELETE FROM group_channel_members WHERE channel_id=$1 AND user_id=$2", f.channels[1], f.viewer); err != nil {
		t.Fatal(err)
	}
	f.visible[f.channels[1]] = false
	channelVolumeCheck(t, f, channelVolumeFetch(f), muted)
	if _, err := f.db.Exec(f.ctx, "DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", f.viewer, f.ids[2]); err != nil {
		t.Fatal(err)
	}
	delete(f.blocked, f.ids[2])
	channelVolumeCheck(t, f, channelVolumeFetch(f), muted)
	if _, err := f.db.Exec(f.ctx, "UPDATE group_channels SET deleted_at=NOW() WHERE id=$1", muted); err != nil {
		t.Fatal(err)
	}
	f.visible[muted] = false
	channelVolumeCheck(t, f, channelVolumeFetch(f), muted)
	markVolumeAllRead(t, f)
	channelVolumeCheck(t, f, channelVolumeFetch(f), muted)
}

func markVolumeAllRead(t testing.TB, f *unreadVolumeFixture) {
	t.Helper()
	last := f.messages[len(f.messages)-1].id
	if _, err := f.db.Exec(f.ctx, "UPDATE conversation_members SET last_read_message_id=$3 WHERE conversation_id=$1 AND user_id=$2", f.room, f.viewer, last); err != nil {
		t.Fatal(err)
	}
	if _, err := f.db.Exec(f.ctx, "UPDATE group_channel_reads SET last_read_message_id=$3 WHERE conversation_id=$1 AND user_id=$2", f.room, f.viewer, last); err != nil {
		t.Fatal(err)
	}
	f.lastRead = last
	for ch := range f.cursors {
		f.cursors[ch] = last
	}
	for _, v := range channelVolumeExpected(f) {
		if v.unread != 0 {
			t.Fatal("fixture not fully read")
		}
	}
}

func BenchmarkChannelVolumeAllRead(b *testing.B) {
	f := newUnreadVolumeFixture(b, 30, 10000)
	markVolumeAllRead(b, f)
	channelVolumeCheck(b, f, channelVolumeFetch(f), -1)
	lat := make([]int64, b.N)
	b.ReportAllocs()
	b.ResetTimer()
	for i := range lat {
		start := time.Now()
		w := channelVolumeFetch(f)
		lat[i] = time.Since(start).Nanoseconds()
		b.StopTimer()
		channelVolumeCheck(b, f, w, -1)
		b.StartTimer()
	}
	b.StopTimer()
	sort.Slice(lat, func(i, j int) bool { return lat[i] < lat[j] })
	b.ReportMetric(float64(lat[(len(lat)*95+99)/100-1]), "p95-ns")
}

func BenchmarkChannelVolume(b *testing.B) {
	for _, tc := range []struct{ topics, messages int }{{0, 0}, {0, 20}, {30, 10000}} {
		b.Run(fmt.Sprintf("topics%d_messages%d", tc.topics, tc.messages), func(b *testing.B) {
			f := newUnreadVolumeFixture(b, tc.topics, tc.messages)
			channelVolumeCheck(b, f, channelVolumeFetch(f), -1)
			lat := make([]int64, b.N)
			b.ReportAllocs()
			b.ResetTimer()
			for i := range lat {
				start := time.Now()
				w := channelVolumeFetch(f)
				lat[i] = time.Since(start).Nanoseconds()
				b.StopTimer()
				channelVolumeCheck(b, f, w, -1)
				b.StartTimer()
			}
			b.StopTimer()
			sort.Slice(lat, func(i, j int) bool { return lat[i] < lat[j] })
			b.ReportMetric(float64(lat[(len(lat)*95+99)/100-1]), "p95-ns")
		})
	}
}
