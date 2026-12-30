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
	mux.Handle("POST /api/auth/data-exports/{id}/download", wrap(s.downloadDataExport))
}

// Claims allowed per export before it is reported as failed.
const dataExportAttempts = 3

// Files that would grow an archive past this size are listed as too_large and
// left out. Chunks are stored in PostgreSQL. A variable so tests can lower it.
var dataExportMaxBytes int64 = 256 << 20

type dataExportProof struct {
	Password      string `json:"password"`
	TwoFactorCode string `json:"twoFactorCode"`
}

func (s *server) decodeDataExportProof(w http.ResponseWriter, r *http.Request, userID int64) (dataExportProof, bool) {
	w.Header().Set("Cache-Control", "no-store")
	var req dataExportProof
	if !decodeAuthBody(w, r, &req) {
		return req, false
	}
	if len(req.Password) < 1 || len(req.Password) > 72 {
		httpx.Error(w, 400, "password required")
		return req, false
	}
	return req, s.allow(w, r, "data-export-account", strconv.FormatInt(userID, 10), 10, 10*time.Minute) &&
		s.allow(w, r, "data-export-ip", clientIP(r, s.trustedProxies), 40, 10*time.Minute)
}

// checkDataExportPassword locks the account row, so one account's requests run in turn.
func checkDataExportPassword(w http.ResponseWriter, r *http.Request, tx pgx.Tx, claims *authx.Claims, password string) bool {
	_, hash, err := lockTwoFactorUser(r.Context(), tx, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "export unavailable")
		return false
	}
	active, err := authx.SessionActive(r.Context(), tx, claims)
	if err != nil {
		httpx.Error(w, 503, "cannot verify session")
		return false
	}
	if !active || !hasPassword(hash) || bcrypt.CompareHashAndPassword([]byte(hash), []byte(password)) != nil {
		httpx.Error(w, 401, "incorrect verification")
		return false
	}
	return true
}

func (s *server) checkDataExportTwoFactor(w http.ResponseWriter, r *http.Request, tx pgx.Tx, userID int64, code string) bool {
	f, err := readTwoFactor(r.Context(), tx, userID)
	if err != nil {
		httpx.Error(w, 503, "export unavailable")
		return false
	}
	if !f.enabled {
		return true
	}
	if !s.allow(w, r, "2fa-account", strconv.FormatInt(userID, 10), 10, 10*time.Minute) {
		return false
	}
	if err = s.consumeTwoFactorCode(r.Context(), tx, userID, f, strings.TrimSpace(code)); err != nil {
		twoFactorCodeError(w, err)
		return false
	}
	return true
}

func (s *server) requestDataExport(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	req, ok := s.decodeDataExportProof(w, r, claims.UserID)
	if !ok {
		return
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "export unavailable")
		return
	}
	defer tx.Rollback(ctx)
	if !checkDataExportPassword(w, r, tx, claims, req.Password) {
		return
	}
	var recent bool
	if err = tx.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM account_data_exports WHERE user_id=$1 AND created_at>NOW()-INTERVAL '24 hours')", claims.UserID).Scan(&recent); err != nil {
		httpx.Error(w, 503, "export unavailable")
		return
	}
	if recent {
		httpx.Error(w, 429, "one export per 24 hours")
		return
	}
	if !s.checkDataExportTwoFactor(w, r, tx, claims.UserID, req.TwoFactorCode) {
		return
	}
	var id int64
	err = tx.QueryRow(ctx, "INSERT INTO account_data_exports(user_id) VALUES($1) RETURNING id", claims.UserID).Scan(&id)
	if err == nil {
		err = recordSecurityAction(ctx, tx, claims.UserID, "data_export_requested", s.requestSecurityInfo(r))
	}
	if err != nil || tx.Commit(ctx) != nil {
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
	if !ok || !s.allow(w, r, "data-export-status", strconv.FormatInt(user, 10), 120, 10*time.Minute) {
		return
	}
	var status string
	var expires *time.Time
	var size int64
	err := s.db.QueryRow(r.Context(), `SELECT CASE WHEN expires_at<=NOW() THEN 'expired'
 WHEN status='queued' AND attempts>=$3 AND available_at<=NOW() THEN 'failed' ELSE status END,expires_at,size_bytes
 FROM account_data_exports WHERE id=$1 AND user_id=$2`, id, user, dataExportAttempts).Scan(&status, &expires, &size)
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
		result["sizeBytes"] = size
		result["downloadUrl"] = fmt.Sprintf("/api/auth/data-exports/%d/download", id)
	}
	httpx.JSON(w, 200, result)
}

// A session alone must not be enough to take the whole archive, so every
// download repeats the password and two-factor check of the request.
func (s *server) downloadDataExport(w http.ResponseWriter, r *http.Request) {
	id, user, ok := s.exportOwner(w, r)
	if !ok {
		return
	}
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	req, ok := s.decodeDataExportProof(w, r, user)
	if !ok {
		return
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "export unavailable")
		return
	}
	defer tx.Rollback(ctx)
	if !checkDataExportPassword(w, r, tx, claims, req.Password) {
		return
	}
	var size int64
	err = tx.QueryRow(ctx, "SELECT size_bytes FROM account_data_exports WHERE id=$1 AND user_id=$2 AND status='ready' AND expires_at>NOW()", id, user).Scan(&size)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "export not available")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "export unavailable")
		return
	}
	if !s.checkDataExportTwoFactor(w, r, tx, user, req.TwoFactorCode) {
		return
	}
	if err = recordSecurityAction(ctx, tx, user, "data_export_downloaded", s.requestSecurityInfo(r)); err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "export unavailable")
		return
	}
	w.Header().Set("Content-Type", "application/zip")
	w.Header().Set("Content-Disposition", "attachment; filename=chatnet-data.zip")
	w.Header().Set("Content-Length", strconv.FormatInt(size, 10))
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.WriteHeader(200)
	// One short query per chunk: a slow client must not hold a pooled connection.
	for part, sent := 0, int64(0); sent < size; part++ {
		var b []byte
		if err = s.db.QueryRow(ctx, "SELECT content FROM account_data_export_chunks WHERE export_id=$1 AND part=$2", id, part).Scan(&b); err != nil {
			return
		}
		if _, err = w.Write(b); err != nil {
			return
		}
		sent += int64(len(b))
	}
}

// Chats behind the owner's PIN stay out of the archive, like in every chat API.
const exportUnlockedChat = ` AND NOT EXISTS(SELECT 1 FROM conversation_members cm WHERE cm.conversation_id=m.conversation_id AND cm.user_id=$1 AND cm.locked_at IS NOT NULL)`

// The same notice goes into every archive, so it does not reveal whether the
// account has locked chats.
const exportNotice = `{
 "vi": "Các cuộc trò chuyện đang khóa không có trong bản xuất này. Để xuất chúng, hãy mở khóa từng cuộc trò chuyện rồi yêu cầu bản xuất mới.",
 "en": "Chats that are locked are not included in this export. To include them, remove the lock from each chat and request a new export.",
 "zh": "此导出不包含已锁定的聊天。如需导出，请先解除每个聊天的锁定，然后重新申请导出。",
 "ja": "ロック中のチャットはこのエクスポートに含まれません。含めるには、各チャットのロックを解除してから、もう一度エクスポートをリクエストしてください。",
 "ko": "잠긴 채팅은 이 내보내기에 포함되지 않습니다. 포함하려면 각 채팅의 잠금을 해제한 후 내보내기를 다시 요청하세요."
}`

// Every query is an explicit field allowlist. Do not serialize whole rows;
// future credential/session/moderation columns must not silently enter exports.
var exportJSONQueries = []struct{ name, query string }{
	{"profile", `SELECT id,email,username,display_name,bio,city,workplace,school,phone_e164,created_at,profile_updated_at FROM users WHERE id=$1`},
	{"privacy", `SELECT searchable_by_username,searchable_by_name,searchable_by_email,searchable_by_phone,allow_friend_requests,show_online_status FROM users WHERE id=$1`},
	{"preferences", `SELECT translation_target,auto_translate,app_locale,updated_at FROM user_preferences WHERE user_id=$1`},
	{"sticker_favorites", `SELECT s.slug,f.created_at FROM user_sticker_favorites f JOIN stickers s ON s.id=f.sticker_id WHERE f.user_id=$1 ORDER BY f.created_at,s.slug`},
	{"notifications", `SELECT direct_messages,group_messages,calls,friend_requests,post_activity,travel_activity,order_activity,show_preview,quiet_enabled,quiet_start,quiet_end,time_zone FROM notification_preferences WHERE user_id=$1`},
	{"friends", `SELECT CASE WHEN user_low=$1 THEN user_high ELSE user_low END AS friend_id,status,requested_by=$1 AS requested_by_me,created_at,updated_at FROM friend_connections WHERE user_low=$1 OR user_high=$1`},
	{"blocks", `SELECT blocked_id,created_at FROM user_blocks WHERE blocker_id=$1`},
	{"messages", `SELECT id,conversation_id,CASE WHEN forwarded OR (saved_kind IS NOT NULL AND client_id IS NULL) THEN '' ELSE text END AS text,kind,forwarded,created_at,edited_at FROM active_chat_messages m WHERE user_id=$1 AND deleted_at IS NULL` + exportUnlockedChat},
	{"posts", `SELECT id,content,visibility,created_at,updated_at,background,publish_location FROM posts WHERE user_id=$1 AND repost_of IS NULL`},
	{"trips", `SELECT id,title,destination,start_date,end_date,shared,current_trip,looking_for_companion,created_at,updated_at FROM travel_trips WHERE user_id=$1`},
	{"trip_stages", `SELECT trip_id,id,day,CASE WHEN updated_by=$1 OR (updated_by IS NULL AND updated_at IS NULL) THEN note ELSE '' END AS note,CASE WHEN updated_by=$1 OR (updated_by IS NULL AND updated_at IS NULL) THEN place_id END AS place_id,version,CASE WHEN updated_by=$1 OR (updated_by IS NULL AND updated_at IS NULL) THEN name END AS name,CASE WHEN updated_by=$1 OR (updated_by IS NULL AND updated_at IS NULL) THEN starts_at END AS starts_at,done FROM travel_trip_stages WHERE user_id=$1 AND deleted_at IS NULL`},
	{"travel_journal", `SELECT id,day,note,title,trip_id,trip_owner_id,shared,created_at,updated_at FROM travel_journal_notes WHERE user_id=$1`},
	{"travel_collections", `SELECT id,title,shared FROM travel_collections WHERE user_id=$1`},
	{"travel_hub_entries", `SELECT id,kind,title,body,place_id,topic_key,start_date,end_date,capacity,published,cancelled,trip_id,created_at FROM travel_hub_entries WHERE owner_id=$1`},
	{"travel_hub_answers", `SELECT id,entry_id,body,helpful,created_at FROM travel_hub_answers WHERE user_id=$1`},
	{"travel_hub_members", `SELECT entry_id,accepted,created_at FROM travel_hub_members WHERE user_id=$1`},
	{"travel_local_preferences", `SELECT enabled FROM travel_local_preferences WHERE user_id=$1`},
	{"travel_wishes", `SELECT code FROM travel_wishes WHERE user_id=$1`},
	{"travel_passport_settings", `SELECT visibility,pinned_badge,appearance_json AS appearance FROM travel_passport_settings WHERE user_id=	{"travel_passport_settings", `SELECT visibility FROM travel_passport_settings WHERE user_id=$1`},
	{"travel_hub_entries", `SELECT id,kind,title,body,place_id,topic_key,start_date,end_date,capacity,published,cancelled,trip_id,created_at FROM travel_hub_entries WHERE owner_id=$1`},
	{"travel_hub_answers", `SELECT id,entry_id,body,helpful,created_at FROM travel_hub_answers WHERE user_id=$1`},
	{"travel_local_preferences", `SELECT enabled FROM travel_local_preferences WHERE user_id=$1`},
`},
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
	{"event_invitees", `SELECT event_id FROM event_invitees WHERE user_id=$1`},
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
 UNION ALL SELECT a.storage_ref,'chat',a.original_name FROM message_attachments a JOIN active_chat_messages m ON m.id=a.message_id WHERE m.user_id=$1 AND m.deleted_at IS NULL AND NOT m.forwarded` + exportUnlockedChat + `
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
func writeExportMedia(ctx context.Context, tx pgx.Tx, z *zip.Writer, store *objectstore.Client, user int64, written *int64) error {
	rows, err := tx.Query(ctx, exportMediaQuery, user)
	if err != nil {
		return err
	}
	defer rows.Close()
	omitted := map[string]string{}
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
			omitted[ref] = "missing"
			continue
		}
		if err != nil {
			return errors.New("export media unavailable")
		}
		// An unknown length (-1) cannot be checked against the limit.
		if response.ContentLength < 0 || *written+response.ContentLength > dataExportMaxBytes {
			response.Body.Close()
			omitted[ref] = "too_large"
			continue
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
		if status := omitted[ref]; status != "" {
			entry["status"] = status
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

// The claim commits before the archive is built, so no row lock is held while
// media streams. A failed or crashed run waits for available_at, and rows with
// fewer attempts go first, so one bad export cannot hold up the others.
func (s *server) processOneDataExport(ctx context.Context, store *objectstore.Client) (bool, error) {
	var id, user int64
	var attempt int
	// The ten-minute lease outlasts the worker's five-minute timeout.
	err := s.db.QueryRow(ctx, `UPDATE account_data_exports SET attempts=attempts+1,available_at=NOW()+INTERVAL '10 minutes'
 WHERE id=(SELECT id FROM account_data_exports WHERE status='queued' AND attempts<$1 AND available_at<=NOW()
 ORDER BY attempts,id FOR UPDATE SKIP LOCKED LIMIT 1) RETURNING id,user_id,attempts`, dataExportAttempts).Scan(&id, &user, &attempt)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	if err = s.buildDataExport(ctx, store, id, user, attempt); err == nil {
		return true, nil
	}
	// The run may have failed because ctx expired; the backoff must still be saved.
	retry, cancel := context.WithTimeout(context.WithoutCancel(ctx), 5*time.Second)
	defer cancel()
	_, retryErr := s.db.Exec(retry, `UPDATE account_data_exports
 SET available_at=NOW()+CASE WHEN attempts<$3 THEN attempts*INTERVAL '10 minutes' ELSE INTERVAL '0' END
 WHERE id=$1 AND status='queued' AND attempts=$2`, id, attempt, dataExportAttempts)
	return false, errors.Join(err, retryErr)
}

// One write transaction keeps partial archives private. A separate read-only
// snapshot streams rows without buffering the full archive.
func (s *server) buildDataExport(ctx context.Context, store *objectstore.Client, id, user int64, attempt int) error {
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)
	snapshot, err := s.db.BeginTx(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly})
	if err != nil {
		return err
	}
	defer snapshot.Rollback(ctx)
	w := &exportChunkWriter{ctx: ctx, tx: tx, id: id, buf: make([]byte, 0, 65536)}
	z := zip.NewWriter(w)
	notice, err := z.Create("notice.json")
	if err != nil {
		return err
	}
	if _, err = io.WriteString(notice, exportNotice); err != nil {
		return err
	}
	for _, q := range exportJSONQueries {
		if err = writeExportJSON(ctx, snapshot, z, q.name, q.query, user); err != nil {
			return err
		}
	}
	if err = writeExportMedia(ctx, snapshot, z, store, user, &w.size); err != nil {
		return err
	}
	if err = z.Close(); err != nil {
		return err
	}
	if err = w.flush(); err != nil {
		return err
	}
	if err = snapshot.Commit(ctx); err != nil {
		return err
	}
	// The attempt number rejects a run whose lease was taken over by another worker.
	tag, err := tx.Exec(ctx, "UPDATE account_data_exports SET status='ready',size_bytes=$2,expires_at=NOW()+INTERVAL '7 days',attempts=0,available_at=NOW() WHERE id=$1 AND status='queued' AND attempts=$3", id, w.size, attempt)
	if err != nil {
		return err
	}
	if tag.RowsAffected() != 1 {
		return errors.New("export claim lost")
	}
	// Keep one stored archive per account.
	if _, err = tx.Exec(ctx, `WITH replaced AS (UPDATE account_data_exports SET status='expired',size_bytes=0 WHERE user_id=$1 AND id<$2 AND status='ready' RETURNING id)
 DELETE FROM account_data_export_chunks WHERE export_id IN (SELECT id FROM replaced)`, user, id); err != nil {
		return err
	}
	return tx.Commit(ctx)
}
func (s *server) expireDataExports(ctx context.Context) error {
	_, err := s.db.Exec(ctx, `WITH expired AS (UPDATE account_data_exports SET status='expired',size_bytes=0 WHERE status='ready' AND expires_at<=NOW() RETURNING id)
 DELETE FROM account_data_export_chunks WHERE export_id IN (SELECT id FROM expired)`)
	return err
}

// Like the queue, the claim commits before the send and a failed email backs
// off behind the others. It is retried until the archive expires.
func (s *server) notifyDataExport(ctx context.Context, client *mailer.Client) error {
	var id int64
	var email string
	err := s.db.QueryRow(ctx, `UPDATE account_data_exports e SET attempts=e.attempts+1,available_at=NOW()+(e.attempts+1)*INTERVAL '10 minutes'
 FROM users u WHERE u.id=e.user_id AND e.id=(SELECT id FROM account_data_exports
 WHERE status='ready' AND expires_at>NOW() AND notified_at IS NULL AND available_at<=NOW()
 ORDER BY attempts,id FOR UPDATE SKIP LOCKED LIMIT 1) RETURNING e.id,u.email`).Scan(&id, &email)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil
	}
	if err != nil {
		return err
	}
	if err = client.Send(ctx, mailer.Message{To: email, Subject: "Your ChatNet data export is ready", Text: "Sign in to ChatNet to download your export. It expires after 7 days."}, fmt.Sprintf("account-export-%d", id)); err != nil {
		return err
	}
	_, err = s.db.Exec(ctx, "UPDATE account_data_exports SET notified_at=NOW() WHERE id=$1", id)
	return err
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