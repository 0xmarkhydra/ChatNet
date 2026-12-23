package main

import (
	"archive/zip"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/mailer"
	"chatnet/internal/objectstore"
	"github.com/jackc/pgx/v5"
	"golang.org/x/crypto/bcrypt"
)

// Draft contract for AGENT-64 review. Do not mount or start the worker in main
// until the owner has approved the export allowlist.
func (s *server) registerDataExports(mux *http.ServeMux) {
	wrap := func(h http.HandlerFunc) http.Handler {
		return authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h)
	}
	mux.Handle("POST /api/auth/data-exports", wrap(s.requestDataExport))
	mux.Handle("GET /api/auth/data-exports/{id}", wrap(s.getDataExport))
	mux.Handle("GET /api/auth/data-exports/{id}/download", wrap(s.downloadDataExport))
}

func (s *server) requestDataExport(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	w.Header().Set("Cache-Control", "no-store")
	var req struct {
		Password      string `json:"password"`
		TwoFactorCode string `json:"twoFactorCode"`
	}
	if !decodeAuthBody(w, r, &req) {
		return
	}
	if len(req.Password) < 1 || len(req.Password) > 72 {
		httpx.Error(w, 400, "password required")
		return
	}
	if !s.allow(w, r, "data-export-account", strconv.FormatInt(claims.UserID, 10), 10, 10*time.Minute) || !s.allow(w, r, "data-export-ip", clientIP(r, s.trustedProxies), 40, 10*time.Minute) {
		return
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "export unavailable")
		return
	}
	defer tx.Rollback(ctx)
	u, hash, err := lockTwoFactorUser(ctx, tx, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "export unavailable")
		return
	}
	active, err := authx.SessionActive(ctx, tx, claims)
	if err != nil {
		httpx.Error(w, 503, "cannot verify session")
		return
	}
	if !active || !hasPassword(hash) || bcrypt.CompareHashAndPassword([]byte(hash), []byte(req.Password)) != nil {
		httpx.Error(w, 401, "incorrect verification")
		return
	}
	var recent bool
	if err = tx.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM account_data_exports WHERE user_id=$1 AND created_at>NOW()-INTERVAL '24 hours')", u.ID).Scan(&recent); err != nil {
		httpx.Error(w, 503, "export unavailable")
		return
	}
	if recent {
		httpx.Error(w, 429, "one export per 24 hours")
		return
	}
	f, err := readTwoFactor(ctx, tx, u.ID)
	if err != nil {
		httpx.Error(w, 503, "export unavailable")
		return
	}
	if f.enabled {
		if !s.allow(w, r, "2fa-account", strconv.FormatInt(u.ID, 10), 10, 10*time.Minute) {
			return
		}
		if err = s.consumeTwoFactorCode(ctx, tx, u.ID, f, strings.TrimSpace(req.TwoFactorCode)); err != nil {
			twoFactorCodeError(w, err)
			return
		}
	}
	var id int64
	if err = tx.QueryRow(ctx, "INSERT INTO account_data_exports(user_id) VALUES($1) RETURNING id", u.ID).Scan(&id); err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "export unavailable")
		return
	}
	httpx.JSON(w, 202, map[string]any{"id": id, "status": "queued"})
}

func (s *server) exportOwner(w http.ResponseWriter, r *http.Request) (int64, int64, bool) {
	w.Header().Set("Cache-Control", "no-store")
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil || id < 1 {
		httpx.Error(w, 400, "invalid export id")
		return 0, 0, false
	}
	active, err := authx.SessionActive(r.Context(), s.db, claims)
	if err != nil {
		httpx.Error(w, 503, "cannot verify session")
		return 0, 0, false
	}
	if !active {
		httpx.Error(w, 401, "session expired")
		return 0, 0, false
	}
	return id, claims.UserID, true
}
func (s *server) getDataExport(w http.ResponseWriter, r *http.Request) {
	id, user, ok := s.exportOwner(w, r)
	if !ok {
		return
	}
	var status string
	var expires, until *time.Time
	var size int64
	err := s.db.QueryRow(r.Context(), `UPDATE account_data_exports
 SET download_until=CASE WHEN status='ready' AND expires_at>NOW() THEN LEAST(expires_at,NOW()+INTERVAL '5 minutes') ELSE NULL END
 WHERE id=$1 AND user_id=$2 RETURNING CASE WHEN expires_at<=NOW() THEN 'expired' ELSE status END,expires_at,download_until,size_bytes`, id, user).Scan(&status, &expires, &until, &size)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "export not found")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "export unavailable")
		return
	}
	result := map[string]any{"id": id, "status": status}
	if status == "ready" {
		result["expiresAt"] = expires
		result["downloadUntil"] = until
		result["sizeBytes"] = size
		result["downloadUrl"] = fmt.Sprintf("/api/auth/data-exports/%d/download", id)
	}
	httpx.JSON(w, 200, result)
}
func (s *server) downloadDataExport(w http.ResponseWriter, r *http.Request) {
	id, user, ok := s.exportOwner(w, r)
	if !ok {
		return
	}
	ctx := r.Context()
	tx, err := s.db.BeginTx(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly})
	if err != nil {
		httpx.Error(w, 503, "export unavailable")
		return
	}
	defer tx.Rollback(ctx)
	var size int64
	err = tx.QueryRow(ctx, "SELECT size_bytes FROM account_data_exports WHERE id=$1 AND user_id=$2 AND status='ready' AND expires_at>NOW() AND download_until>NOW()", id, user).Scan(&size)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "export not available")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "export unavailable")
		return
	}
	rows, err := tx.Query(ctx, "SELECT content FROM account_data_export_chunks WHERE export_id=$1 ORDER BY part", id)
	if err != nil {
		httpx.Error(w, 503, "export unavailable")
		return
	}
	defer rows.Close()
	w.Header().Set("Content-Type", "application/zip")
	w.Header().Set("Content-Disposition", "attachment; filename=chatnet-data.zip")
	w.Header().Set("Content-Length", strconv.FormatInt(size, 10))
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.WriteHeader(200)
	for rows.Next() {
		var b []byte
		if rows.Scan(&b) != nil {
			return
		}
		if _, err = w.Write(b); err != nil {
			return
		}
	}
}

// Every query is an explicit field allowlist. Do not serialize whole rows;
// future credential/session/moderation columns must not silently enter exports.
var exportJSONQueries = []struct{ name, query string }{
	{"profile", `SELECT id,email,username,display_name,bio,city,workplace,school,phone_e164,created_at,profile_updated_at FROM users WHERE id=$1`},
	{"privacy", `SELECT searchable_by_username,searchable_by_name,searchable_by_email,searchable_by_phone,allow_friend_requests,show_online_status FROM users WHERE id=$1`},
	{"preferences", `SELECT translation_target,auto_translate,app_locale,updated_at FROM user_preferences WHERE user_id=$1`},
	{"notifications", `SELECT direct_messages,group_messages,calls,friend_requests,post_activity,travel_activity,order_activity,show_preview,quiet_enabled,quiet_start,quiet_end,time_zone FROM notification_preferences WHERE user_id=$1`},
	{"friends", `SELECT CASE WHEN user_low=$1 THEN user_high ELSE user_low END AS friend_id,status,requested_by=$1 AS requested_by_me,created_at,updated_at FROM friend_connections WHERE user_low=$1 OR user_high=$1`},
	{"blocks", `SELECT blocked_id,created_at FROM user_blocks WHERE blocker_id=$1`},
	{"messages", `SELECT id,conversation_id,CASE WHEN forwarded OR (saved_kind IS NOT NULL AND client_id IS NULL) THEN '' ELSE text END AS text,kind,forwarded,created_at,edited_at FROM active_chat_messages WHERE user_id=$1 AND deleted_at IS NULL`},
	{"posts", `SELECT id,content,visibility,created_at,updated_at,background,publish_location FROM posts WHERE user_id=$1 AND repost_of IS NULL`},
	{"trips", `SELECT id,title,destination,start_date,end_date,shared,current_trip,looking_for_companion,created_at,updated_at FROM travel_trips WHERE user_id=$1`},
	{"trip_stages", `SELECT trip_id,id,day,CASE WHEN updated_by=$1 OR (updated_by IS NULL AND updated_at IS NULL) THEN note ELSE '' END AS note,CASE WHEN updated_by=$1 OR (updated_by IS NULL AND updated_at IS NULL) THEN place_id END AS place_id,version,CASE WHEN updated_by=$1 OR (updated_by IS NULL AND updated_at IS NULL) THEN name END AS name,CASE WHEN updated_by=$1 OR (updated_by IS NULL AND updated_at IS NULL) THEN starts_at END AS starts_at,done FROM travel_trip_stages WHERE user_id=$1 AND deleted_at IS NULL`},
	{"travel_journal", `SELECT id,day,note,title,trip_id,trip_owner_id,shared,created_at,updated_at FROM travel_journal_notes WHERE user_id=$1`},
	{"travel_collections", `SELECT id,title,shared FROM travel_collections WHERE user_id=$1`},
	{"travel_wishes", `SELECT code FROM travel_wishes WHERE user_id=$1`},
	{"travel_passport_settings", `SELECT visibility FROM travel_passport_settings WHERE user_id=$1`},
	{"trip_expenses", `SELECT trip_id,id,name,amount_minor,currency,day,split_method,version FROM travel_expenses WHERE creator_id=$1 AND deleted_at IS NULL`},
	{"my_expense_shares", `SELECT trip_id,expense_id,amount_minor,parts FROM travel_expense_shares WHERE participant_id=$1`},
	{"orders", `SELECT id,CASE WHEN buyer_id=$1 THEN 'buyer' ELSE 'seller' END AS role,amount_total,price_unit,status,created_at FROM market_orders WHERE buyer_id=$1 OR seller_id=$1`},
	{"order_items", `SELECT i.order_id,i.product_id,i.title,i.unit_price,i.quantity FROM market_order_items i JOIN market_orders o ON o.id=i.order_id WHERE o.buyer_id=$1 OR o.seller_id=$1`},
	{"comments", `SELECT id,post_id,parent_id,content,created_at,updated_at FROM comments WHERE user_id=$1`},
	{"stories", `SELECT id,kind,text_content,text_background,created_at,expires_at,highlight_title FROM stories WHERE user_id=$1`},
	{"trip_packing", `SELECT trip_id,id,name,packed,position,updated_at FROM travel_packing_items WHERE user_id=$1`},
	{"trip_documents", `SELECT trip_id,id,kind,name,event_at,shared,file_name,content_type,size_bytes,updated_at FROM travel_documents WHERE creator_id=$1`},
	{"trusted_contacts", `SELECT contact_id,status,requested_safety,requested_location,receive_safety,receive_location,created_at,accepted_at FROM trusted_contacts WHERE owner_id=$1`},
	{"saved_places", `SELECT place_id,created_at FROM saved_places WHERE user_id=$1`},
	{"saved_custom_places", `SELECT id,place_key,name,category,address,note,lat,lng,created_at FROM saved_custom_places WHERE user_id=$1`},
	{"market_products", `SELECT id,title,description,price_amount,price_unit,stock,status,category,item_condition,city,district,created_at,updated_at,moderation_removed_at FROM market_products WHERE seller_id=$1`},
	{"market_reviews", `SELECT r.order_id,r.rating,r.comment,r.created_at,r.updated_at FROM market_order_reviews r JOIN market_orders o ON o.id=r.order_id WHERE o.buyer_id=$1`},
	{"place_reviews", `SELECT id,place_id,rating,comment,original_language,created_at,updated_at,removed_at FROM place_reviews WHERE user_id=$1`},
	{"events", `SELECT id,title,description,location,city,starts_at,ends_at,status,cancelled_at,conversation_id,created_at FROM social_events WHERE creator_id=$1`},
	{"event_rsvps", `SELECT event_id,status,updated_at FROM social_event_rsvps WHERE user_id=$1`},
	{"follows", `SELECT CASE WHEN follower_id=$1 THEN followed_id ELSE follower_id END AS account_id,CASE WHEN follower_id=$1 THEN 'following' ELSE 'follower' END AS direction,created_at FROM user_follows WHERE follower_id=$1 OR followed_id=$1`},
	{"translation_history", `SELECT id,source_text,target_language,translated_text,favorite,created_at FROM translation_history WHERE user_id=$1 AND (favorite OR created_at>NOW()-INTERVAL '90 days')`},
	{"translation_history_settings", `SELECT enabled FROM translation_history_settings WHERE user_id=$1`},
	{"security_history", `SELECT kind,browser,device_type,network_hint,new_device,attempts,created_at FROM account_security_events WHERE user_id=$1 AND created_at>NOW()-INTERVAL '90 days'`},
}

// Media references are discovered only through records authored by the account.
// The storage prefix check below excludes forwarded/imported objects belonging
// to anyone else. The archive contains no presigned URLs or storage credentials.
const exportMediaQuery = `SELECT DISTINCT ON (ref,scope) ref,scope,name FROM (
 SELECT avatar_ref AS ref,'profile' AS scope,'avatar' AS name FROM users WHERE id=$1
 UNION ALL SELECT cover_ref,'profile','cover' FROM users WHERE id=$1
 UNION ALL SELECT a.storage_ref,'chat',a.original_name FROM message_attachments a JOIN active_chat_messages m ON m.id=a.message_id WHERE m.user_id=$1 AND m.deleted_at IS NULL AND NOT m.forwarded
 UNION ALL SELECT a.storage_ref,'feed',a.original_name FROM post_attachments a JOIN posts p ON p.id=a.post_id WHERE p.user_id=$1 AND p.repost_of IS NULL
 UNION ALL SELECT storage_ref,'story',original_name FROM stories WHERE user_id=$1 AND expires_at>NOW()
 UNION ALL SELECT media->>'storageRef','feed',COALESCE(media->>'name','memory') FROM travel_memories WHERE user_id=$1
 UNION ALL SELECT p->>'storageRef','feed',COALESCE(p->>'name','trip photo') FROM travel_trip_stages t CROSS JOIN LATERAL jsonb_array_elements(t.photos) p WHERE t.user_id=$1
 UNION ALL SELECT p->>'storageRef','feed',COALESCE(p->>'name','journal photo') FROM travel_journal_notes t CROSS JOIN LATERAL jsonb_array_elements(t.photos) p WHERE t.user_id=$1
 UNION ALL SELECT storage_ref,'travel-document',file_name FROM travel_documents WHERE creator_id=$1
 UNION ALL SELECT item->>'storageRef','feed',COALESCE(item->>'name','product image') FROM market_products p CROSS JOIN LATERAL jsonb_array_elements(p.images) item WHERE p.seller_id=$1
 ) x WHERE ref IS NOT NULL AND ref<>'' ORDER BY ref,scope,name`

type exportChunkWriter struct {
	ctx  context.Context
	tx   pgx.Tx
	id   int64
	part int
	size int64
	buf  []byte
}

func (w *exportChunkWriter) Write(p []byte) (int, error) {
	total := len(p)
	for len(p) > 0 {
		n := min(len(p), 65536-len(w.buf))
		w.buf = append(w.buf, p[:n]...)
		p = p[n:]
		if len(w.buf) == 65536 {
			if err := w.flush(); err != nil {
				return total - len(p), err
			}
		}
	}
	return total, nil
}
func (w *exportChunkWriter) flush() error {
	if len(w.buf) == 0 {
		return nil
	}
	if _, err := w.tx.Exec(w.ctx, "INSERT INTO account_data_export_chunks(export_id,part,content) VALUES($1,$2,$3)", w.id, w.part, w.buf); err != nil {
		return err
	}
	w.size += int64(len(w.buf))
	w.part++
	w.buf = w.buf[:0]
	return nil
}
func writeExportJSON(ctx context.Context, tx pgx.Tx, z *zip.Writer, name, query string, user int64) error {
	f, err := z.Create(name + ".json")
	if err != nil {
		return err
	}
	rows, err := tx.Query(ctx, "SELECT row_to_json(q) FROM ("+query+") q", user)
	if err != nil {
		return fmt.Errorf("export section %s: %w", name, err)
	}
	defer rows.Close()
	if _, err = io.WriteString(f, "["); err != nil {
		return err
	}
	first := true
	for rows.Next() {
		var b []byte
		if err = rows.Scan(&b); err != nil {
			return err
		}
		if !first {
			if _, err = io.WriteString(f, ","); err != nil {
				return err
			}
		}
		first = false
		if _, err = f.Write(b); err != nil {
			return err
		}
	}
	if err = rows.Err(); err != nil {
		return err
	}
	_, err = io.WriteString(f, "]")
	return err
}
func writeExportMedia(ctx context.Context, tx pgx.Tx, z *zip.Writer, store *objectstore.Client, user int64) error {
	rows, err := tx.Query(ctx, exportMediaQuery, user)
	if err != nil {
		return err
	}
	defer rows.Close()
	missing := map[string]bool{}
	index := 0
	for rows.Next() {
		var ref, scope, name string
		if err = rows.Scan(&ref, &scope, &name); err != nil {
			return err
		}
		if !store.Configured() {
			return errors.New("export media storage unavailable")
		}
		if !store.Owns(ref, scope, user) {
			continue
		}
		response, err := store.Open(ctx, ref, "")
		if errors.Is(err, objectstore.ErrObjectNotFound) {
			missing[ref] = true
			continue
		}
		if err != nil {
			return errors.New("export media unavailable")
		}
		index++
		// Fixed names avoid untrusted path traversal; no ref or signed URL is exposed.
		f, err := z.Create(fmt.Sprintf("files/%08d", index))
		if err == nil {
			_, err = io.Copy(f, response.Body)
		}
		closeErr := response.Body.Close()
		if err != nil {
			return err
		}
		if closeErr != nil {
			return closeErr
		}
	}
	if err = rows.Err(); err != nil {
		return err
	}
	rows.Close()
	// Repeat the same ordered snapshot to write the manifest without retaining
	// all file names in memory; attached object names never become ZIP paths.
	manifest, err := z.Create("files.json")
	if err != nil {
		return err
	}
	rows, err = tx.Query(ctx, exportMediaQuery, user)
	if err != nil {
		return err
	}
	defer rows.Close()
	if _, err = io.WriteString(manifest, "["); err != nil {
		return err
	}
	index = 0
	first := true
	for rows.Next() {
		var ref, scope, name string
		if err = rows.Scan(&ref, &scope, &name); err != nil {
			return err
		}
		if !store.Owns(ref, scope, user) {
			continue
		}
		if !first {
			if _, err = io.WriteString(manifest, ","); err != nil {
				return err
			}
		}
		first = false
		entry := map[string]string{"name": name, "scope": scope}
		if missing[ref] {
			entry["status"] = "missing"
		} else {
			index++
			entry["path"] = fmt.Sprintf("files/%08d", index)
		}
		b, err := json.Marshal(entry)
		if err != nil {
			return err
		}
		if _, err = manifest.Write(b); err != nil {
			return err
		}
	}
	if err = rows.Err(); err != nil {
		return err
	}
	_, err = io.WriteString(manifest, "]")
	return err
}

// A row lock plus one atomic write transaction keeps partial archives private
// and automatically rolls back on worker crash. A separate read-only snapshot
// streams rows without buffering the full archive or blocking inserts on its cursor.
func (s *server) processOneDataExport(ctx context.Context, store *objectstore.Client) (bool, error) {
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return false, err
	}
	defer tx.Rollback(ctx)
	var id, user int64
	err = tx.QueryRow(ctx, "SELECT id,user_id FROM account_data_exports WHERE status='queued' ORDER BY id FOR UPDATE SKIP LOCKED LIMIT 1").Scan(&id, &user)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	snapshot, err := s.db.BeginTx(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly})
	if err != nil {
		return false, err
	}
	defer snapshot.Rollback(ctx)
	w := &exportChunkWriter{ctx: ctx, tx: tx, id: id, buf: make([]byte, 0, 65536)}
	z := zip.NewWriter(w)
	for _, q := range exportJSONQueries {
		if err = writeExportJSON(ctx, snapshot, z, q.name, q.query, user); err != nil {
			return false, err
		}
	}
	if err = writeExportMedia(ctx, snapshot, z, store, user); err != nil {
		return false, err
	}
	if err = z.Close(); err != nil {
		return false, err
	}
	if err = w.flush(); err != nil {
		return false, err
	}
	if err = snapshot.Commit(ctx); err != nil {
		return false, err
	}
	if _, err = tx.Exec(ctx, "UPDATE account_data_exports SET status='ready',size_bytes=$2,expires_at=NOW()+INTERVAL '7 days' WHERE id=$1", id, w.size); err != nil {
		return false, err
	}
	return true, tx.Commit(ctx)
}
func (s *server) expireDataExports(ctx context.Context) error {
	_, err := s.db.Exec(ctx, `WITH expired AS (UPDATE account_data_exports SET status='expired',download_until=NULL,size_bytes=0 WHERE status='ready' AND expires_at<=NOW() RETURNING id)
 DELETE FROM account_data_export_chunks WHERE export_id IN (SELECT id FROM expired)`)
	return err
}
func (s *server) notifyDataExport(ctx context.Context, client *mailer.Client) error {
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)
	var id int64
	var email string
	err = tx.QueryRow(ctx, `SELECT e.id,u.email FROM account_data_exports e JOIN users u ON u.id=e.user_id WHERE e.status='ready' AND e.expires_at>NOW() AND e.notified_at IS NULL ORDER BY e.id FOR UPDATE OF e SKIP LOCKED LIMIT 1`).Scan(&id, &email)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil
	}
	if err != nil {
		return err
	}
	if err = client.Send(ctx, mailer.Message{To: email, Subject: "Your ChatNet data export is ready", Text: "Sign in to ChatNet to download your export. It expires after 7 days."}, fmt.Sprintf("account-export-%d", id)); err != nil {
		return err
	}
	if _, err = tx.Exec(ctx, "UPDATE account_data_exports SET notified_at=NOW() WHERE id=$1", id); err != nil {
		return err
	}
	return tx.Commit(ctx)
}

func (s *server) runDataExportWorker(ctx context.Context, store *objectstore.Client, client *mailer.Client) {
	ticker := time.NewTicker(15 * time.Second)
	defer ticker.Stop()
	for {
		if ctx.Err() != nil {
			return
		}
		work, cancel := context.WithTimeout(ctx, 5*time.Minute)
		_ = s.expireDataExports(work)
		_, _ = s.processOneDataExport(work, store)
		_ = s.notifyDataExport(work, client)
		cancel()
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}
