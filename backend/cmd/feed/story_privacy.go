package main

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"sort"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/config"
	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
)

const maxStoryHiddenViewers = 500
const storyMediaTTL = time.Hour

func (s *server) storyHiddenViewers(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	c, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	if r.Method == http.MethodGet {
		rows, err := s.db.Query(ctx, "SELECT viewer_id FROM story_hidden_viewers WHERE owner_id=$1 ORDER BY viewer_id", c.UserID)
		if err != nil {
			httpx.Error(w, 503, "story privacy unavailable")
			return
		}
		defer rows.Close()
		ids := []int64{}
		for rows.Next() {
			var id int64
			if err = rows.Scan(&id); err != nil {
				httpx.Error(w, 503, "story privacy unavailable")
				return
			}
			ids = append(ids, id)
		}
		if rows.Err() != nil {
			httpx.Error(w, 503, "story privacy unavailable")
			return
		}
		httpx.JSON(w, 200, map[string]any{"userIds": ids})
		return
	}
	var in struct {
		UserIDs *[]int64 `json:"userIds"`
	}
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 16*1024))
	d.DisallowUnknownFields()
	if d.Decode(&in) != nil || d.Decode(new(any)) != io.EOF || in.UserIDs == nil || len(*in.UserIDs) > maxStoryHiddenViewers {
		httpx.Error(w, 400, "invalid hidden viewers")
		return
	}
	ids := *in.UserIDs
	seen := map[int64]bool{}
	for _, id := range ids {
		if id <= 0 || id == c.UserID || seen[id] {
			httpx.Error(w, 400, "invalid hidden viewers")
			return
		}
		seen[id] = true
	}
	sort.Slice(ids, func(i, j int) bool { return ids[i] < ids[j] })
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "story privacy unavailable")
		return
	}
	defer tx.Rollback(ctx)
	if _, err = tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended('chatnet:story-privacy:' || $1::bigint::text,0))`, c.UserID); err != nil {
		httpx.Error(w, 503, "story privacy unavailable")
		return
	}
	var count int
	if err = tx.QueryRow(ctx, "SELECT count(*) FROM users WHERE id=ANY($1::bigint[])", ids).Scan(&count); err != nil {
		httpx.Error(w, 503, "story privacy unavailable")
		return
	}
	if count != len(ids) {
		httpx.Error(w, 400, "invalid hidden viewers")
		return
	}
	if _, err = tx.Exec(ctx, "DELETE FROM story_hidden_viewers WHERE owner_id=$1", c.UserID); err != nil {
		httpx.Error(w, 503, "story privacy unavailable")
		return
	}
	if _, err = tx.Exec(ctx, "INSERT INTO story_hidden_viewers(owner_id,viewer_id) SELECT $1, unnest($2::bigint[])", c.UserID, ids); err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "story privacy unavailable")
		return
	}
	httpx.JSON(w, 200, map[string]any{"userIds": ids})
}

func (s *server) storyMediaMAC(id, viewer, expiry int64) []byte {
	mac := hmac.New(sha256.New, []byte("story-media-v1:"+s.jwtSecret))
	fmt.Fprintf(mac, "%d:%d:%d", id, viewer, expiry)
	return mac.Sum(nil)
}
func (s *server) signStoryMedia(item *mediax.Attachment, id, viewer int64) {
	if item == nil {
		return
	}
	item.URL = ""
	if id <= 0 || viewer <= 0 || item.StorageRef == "" || s.storage == nil || !s.storage.Configured() {
		return
	}
	expiry := time.Now().UTC().Add(storyMediaTTL).Unix()
	origin := strings.TrimRight(config.Env("MEDIA_PUBLIC_ORIGIN", "https://api-chat.codelocal.cloud"), "/")
	item.URL = fmt.Sprintf("%s/api/stories/%d/media?viewer=%d&expires=%d&sig=%s", origin, id, viewer, expiry, hex.EncodeToString(s.storyMediaMAC(id, viewer, expiry)))
}
func (s *server) verifyStoryMedia(id int64, q url.Values) (int64, bool) {
	if len(q["viewer"]) != 1 || len(q["expires"]) != 1 || len(q["sig"]) != 1 {
		return 0, false
	}
	viewer, e := strconv.ParseInt(q.Get("viewer"), 10, 64)
	if e != nil || viewer <= 0 || id <= 0 {
		return 0, false
	}
	expiry, e := strconv.ParseInt(q.Get("expires"), 10, 64)
	now := time.Now().UTC().Unix()
	if e != nil || expiry <= now || expiry > now+int64(storyMediaTTL.Seconds())+1 {
		return 0, false
	}
	sig, e := hex.DecodeString(q.Get("sig"))
	if e != nil {
		return 0, false
	}
	return viewer, hmac.Equal(sig, s.storyMediaMAC(id, viewer, expiry))
}
func (s *server) serveStoryMedia(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store, max-age=0")
	w.Header().Set("Referrer-Policy", "no-referrer")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	notFound := func() { httpx.Error(w, 404, "story not found") }
	id, e := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if e != nil || id <= 0 {
		notFound()
		return
	}
	viewer, ok := s.verifyStoryMedia(id, r.URL.Query())
	if !ok {
		notFound()
		return
	}
	// Native media clients can still send their bearer token; it must match the
	// viewer capability. Browser media elements can use the scoped URL alone.
	if r.Header.Get("Authorization") != "" {
		claims, err := authx.Parse(s.jwtSecret, authx.TokenFromRequest(r))
		if err != nil || claims.UserID != viewer {
			notFound()
			return
		}
		active, err := authx.SessionActive(r.Context(), s.db, claims)
		if err != nil || !active {
			notFound()
			return
		}
	}
	var ref, typ string
	var owner int64
	if e = s.db.QueryRow(r.Context(), `SELECT s.storage_ref,s.content_type,s.user_id FROM stories s WHERE s.id=$1
 AND s.moderation_removed_at IS NULL AND s.kind IN ('image','video') AND (s.expires_at>NOW() OR s.highlight_title IS NOT NULL) AND story_viewer_allowed(s.user_id,$2)`, id, viewer).Scan(&ref, &typ, &owner); e != nil {
		notFound()
		return
	}
	if s.storage == nil || !s.storage.Configured() {
		httpx.Error(w, 503, "media storage unavailable")
		return
	}
	if !s.storage.Owns(ref, "story", owner) {
		notFound()
		return
	}
	byteRange := strings.TrimSpace(r.Header.Get("Range"))
	if len(byteRange) > 128 || (byteRange != "" && (!strings.HasPrefix(byteRange, "bytes=") || strings.Contains(byteRange, ","))) {
		httpx.Error(w, 416, "invalid range")
		return
	}
	resp, e := s.storage.Open(r.Context(), ref, byteRange)
	if e != nil {
		httpx.Error(w, 502, "media unavailable")
		return
	}
	defer resp.Body.Close()
	switch strings.ToLower(strings.TrimSpace(strings.Split(typ, ";")[0])) {
	case "image/jpeg", "image/png", "image/webp", "image/gif", "image/heic", "image/heif", "video/mp4", "video/quicktime", "video/x-m4v", "video/webm":
		w.Header().Set("Content-Type", typ)
	default:
		w.Header().Set("Content-Type", "application/octet-stream")
	}
	for _, h := range []string{"Content-Length", "Content-Range", "Accept-Ranges", "ETag"} {
		if v := resp.Header.Get(h); v != "" {
			w.Header().Set(h, v)
		}
	}
	w.WriteHeader(resp.StatusCode)
	_, _ = io.Copy(w, resp.Body)
}
