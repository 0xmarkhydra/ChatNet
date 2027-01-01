package main

import (
	"net/http/httptest"
	"net/url"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
)

func travelLimitOracle(raw string) (int, bool) {
	if raw == "" {
		return 20, true
	}
	if strings.HasPrefix(raw, "+") {
		raw = raw[1:]
	}
	if raw == "" {
		return 0, false
	}
	n := 0
	for _, r := range raw {
		if r < '0' || r > '9' {
			return 0, false
		}
		n = n*10 + int(r-'0')
		if n > 100 {
			return 0, false
		}
	}
	return n, n >= 1
}

func FuzzTravelNotePageAndResource(f *testing.F) {
	const id = "aabbccdd-1234-4567-89ab-0123456789ab"
	for _, limit := range []string{"", "0", "1", "100", "101", "+01", "-1", " 1", "01", "999999999999999999999", "０", "1e2"} {
		for _, mode := range []uint8{0, 1, 2, 3, 4, 5, 6, 7} {
			f.Add(limit, id, int64(1700000000), uint32(123456789), int8(7), mode)
		}
	}
	f.Fuzz(func(t *testing.T, limit, rawID string, seconds int64, nanos uint32, zone int8, mode uint8) {
		if len(limit) > 512 || len(rawID) > 128 {
			return
		}
		key, err := uuid.Parse(rawID)
		if err != nil {
			key = uuid.MustParse(id)
		}
		instant := time.Unix(seconds%4000000000, int64(nanos%1000000000)).UTC().In(time.FixedZone("", int(zone%15)*3600))
		idText := key.String()
		switch mode % 8 {
		case 1:
			idText = strings.ToUpper(idText)
		case 2:
			idText = strings.ReplaceAll(idText, "-", "")
		case 3:
			idText = "urn:uuid:" + idText
		case 4:
			idText = "{" + idText + "}"
		case 5:
			idText += "x"
		case 6:
			idText = uuid.Nil.String()
		case 7:
			idText = ""
		}
		wantID := mode%8 < 5 && key != uuid.Nil
		w := httptest.NewRecorder()
		value, ok := travelResourceID(w, idText)
		if ok != wantID || (ok && value != key.String()) || (!ok && (w.Code != 400 || value != "")) {
			t.Fatalf("resource parser %q: %q %v HTTP%d", idText, value, ok, w.Code)
		}
		after := instant.Format(time.RFC3339Nano) + "/" + idText
		if mode&16 != 0 {
			after = ""
		}
		if mode&32 != 0 {
			after = "invalid/" + idText
		}
		parsed, gotID, cursorOK := travelNoteCursor(after)
		wantCursor := wantID && mode&16 == 0 && mode&32 == 0
		if cursorOK != wantCursor || (cursorOK && (!parsed.Equal(instant) || gotID != key)) {
			t.Fatalf("cursor %q got valid %v want %v", after, cursorOK, wantCursor)
		}
		query := url.Values{"limit": {limit}, "after": {after}}
		r := httptest.NewRequest("GET", "/?"+query.Encode(), nil)
		w = httptest.NewRecorder()
		n, at, cursor, ok := travelPageParams(w, r)
		wantLimit, validLimit := travelLimitOracle(limit)
		// Atoi rejects pathological overflow even with leading zeroes only
		// if their numeric value overflows; compare the independent bounded oracle.
		wantOK := validLimit && (after == "" || wantCursor)
		if ok != wantOK || !ok && (w.Code != 400 || n != 0 || at != nil || cursor != nil) {
			t.Fatalf("page limit=%s cursor=%q valid=%v want=%v", strconv.Quote(limit), after, ok, wantOK)
		}
		if ok {
			if n != wantLimit {
				t.Fatalf("limit=%d want=%d", n, wantLimit)
			}
			if after == "" {
				if at != nil || cursor != nil {
					t.Fatal("unexpected cursor")
				}
			} else if at == nil || cursor == nil || !at.Equal(instant) || *cursor != key.String() {
				t.Fatal("cursor roundtrip failed")
			}
		}
	})
}
