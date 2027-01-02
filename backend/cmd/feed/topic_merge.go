package main

import (
	socialdomain "chatnet/cmd/feed/internal/social"
	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"encoding/json"
	"io"
	"net/http"
)

// Resolve aliases in the same transaction as post and preference updates.
// Restrict destinations to curated topics so merging never creates an alias
// chain or publishes a custom topic's private display metadata.
func (s *server) mergeTopic(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	allowed, err := s.isFeedModerator(r, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "moderation unavailable")
		return
	}
	if !allowed {
		httpx.Error(w, 403, "moderation permission required")
		return
	}
	var body struct {
		Source string `json:"source"`
		Target string `json:"target"`
	}
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 2048))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&body) != nil || decoder.Decode(new(any)) != io.EOF {
		httpx.Error(w, 400, "invalid topic merge")
		return
	}
	source, target := socialdomain.NormalizeTopic(body.Source), socialdomain.NormalizeTopic(body.Target)
	if source == "" || target == "" || !socialdomain.ValidTopic(source) || !socialdomain.ValidTopic(target) || source == target {
		httpx.Error(w, 400, "invalid topic pair")
		return
	}
	ctx := r.Context()
	fail := func() { httpx.Error(w, 503, "topic merge unavailable") }
	tx, err := s.db.Begin(ctx)
	if err != nil {
		fail()
		return
	}
	defer tx.Rollback(ctx)
	// Avoid concurrent writers reintroducing the source during the backfill.
	if _, err = tx.Exec(ctx, `SET LOCAL lock_timeout='2s'; SET LOCAL statement_timeout='10s'; LOCK TABLE posts,topic_preferences,travel_hub_entries IN SHARE ROW EXCLUSIVE MODE`); err != nil {
		fail()
		return
	}
	var existing string
	var valid bool
	err = tx.QueryRow(ctx, `SELECT COALESCE((SELECT topic_key FROM topic_aliases WHERE alias_key=$1),''),
 EXISTS(SELECT 1 FROM topics WHERE key=$2 AND curated) AND NOT EXISTS(SELECT 1 FROM topics WHERE key=$1 AND curated)`, source, target).Scan(&existing, &valid)
	if err != nil {
		fail()
		return
	}
	if !valid || (existing != "" && existing != target) {
		httpx.Error(w, 409, "incompatible topic merge")
		return
	}
	if existing == "" {
		if _, err = tx.Exec(ctx, "INSERT INTO topic_aliases(alias_key,topic_key) VALUES($1,$2)", source, target); err != nil {
			fail()
			return
		}
		posts, err := tx.Exec(ctx, `UPDATE posts SET topic_keys=topic_keys WHERE topic_keys @> ARRAY[$1::text]`, source)
		if err != nil {
			fail()
			return
		}
		prefs, err := tx.Exec(ctx, `WITH moved AS (DELETE FROM topic_preferences WHERE topic_key=$1 RETURNING user_id,preference)
    INSERT INTO topic_preferences(user_id,topic_key,preference)
    SELECT user_id,$2,preference FROM moved
    ON CONFLICT(user_id,topic_key) DO UPDATE SET preference=CASE WHEN topic_preferences.preference='mute' OR EXCLUDED.preference='mute' THEN 'mute' ELSE 'follow' END`, source, target)
		if err != nil {
			fail()
			return
		}
		if _, err = tx.Exec(ctx, "UPDATE travel_hub_entries SET topic_key=$2 WHERE topic_key=$1", source, target); err != nil {
			fail()
			return
		}
		if _, err = tx.Exec(ctx, `INSERT INTO topic_merge_audit(actor_id,source_key,target_key,posts_changed,preferences_changed) VALUES($1,$2,$3,$4,$5)`, claims.UserID, source, target, posts.RowsAffected(), prefs.RowsAffected()); err != nil {
			fail()
			return
		}
	}
	if err = tx.Commit(ctx); err != nil {
		fail()
		return
	}
	httpx.JSON(w, 200, map[string]string{"key": target})
}
