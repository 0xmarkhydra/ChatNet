package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strings"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
	"github.com/jackc/pgx/v5"
)

func (s *server) registerSavedMessages(mux *http.ServeMux) {
	wrap := func(h http.HandlerFunc) http.Handler {
		return authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h)
	}
	mux.Handle("GET /api/conversations/saved", wrap(s.getSavedConversation))
	mux.Handle("POST /api/conversations/saved/import", wrap(s.importSavedMessages))
	mux.Handle("POST /api/conversations/saved/source/{sourceId}", wrap(s.saveSourceMessage))
	mux.Handle("GET /api/conversations/saved/messages/{id}/source", wrap(s.openSavedSource))
}

func ensureSavedConversation(ctx context.Context, tx pgx.Tx, user int64) (conversation, error) {
	c := conversation{Type: "saved", Name: "Saved Messages", MemberCount: 1}
	err := tx.QueryRow(ctx, `INSERT INTO conversations(type,name,direct_key,created_by,saved_owner_id)
 VALUES('direct',$2,$3,$1,$1) ON CONFLICT(saved_owner_id) DO UPDATE SET saved_owner_id=EXCLUDED.saved_owner_id
 RETURNING id,created_at`, user, c.Name, fmt.Sprintf("saved:%d", user)).Scan(&c.ID, &c.CreatedAt)
	if err != nil {
		return c, err
	}
	_, err = tx.Exec(ctx, `INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member') ON CONFLICT DO NOTHING`, c.ID, user)
	return c, err
}

func (s *server) getSavedConversation(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "cannot open saved messages")
		return
	}
	defer tx.Rollback(ctx)
	c, err := ensureSavedConversation(ctx, tx, claims.UserID)
	if err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "cannot open saved messages")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, c)
}

func validSavedKind(kind string) bool {
	return kind == "note" || kind == "file" || kind == "location" || kind == "translation"
}

func (s *server) savedRoomUnlocked(w http.ResponseWriter, r *http.Request, tx pgx.Tx, id, user int64, claims *authx.Claims) bool {
	var locked bool
	if err := tx.QueryRow(r.Context(), "SELECT locked_at IS NOT NULL FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", id, user).Scan(&locked); err != nil {
		httpx.Error(w, 503, "cannot verify saved messages")
		return false
	}
	if locked && !s.isChatLockUnlocked(r.Context(), claims) {
		httpx.JSON(w, 423, map[string]string{"error": "chat_locked"})
		return false
	}
	return true
}

// A saved copy is private; the original link always re-checks membership,
// active channel, cleared/deleted history, blocks and chat lock.
const savedSourceAccessSQL = ` FROM messages m JOIN conversations c ON c.id=m.conversation_id
 JOIN conversation_members cm ON cm.conversation_id=c.id AND cm.user_id=$2
 WHERE m.id=$1 AND m.deleted_at IS NULL AND m.expires_at IS NULL AND m.id>cm.cleared_through_message_id
 AND c.saved_owner_id IS NULL AND (cm.locked_at IS NULL OR $3::boolean)
 AND chat_channel_visible(m.conversation_id,m.channel_id,$2) AND NOT EXISTS(SELECT 1 FROM group_channels gc WHERE gc.id=m.channel_id AND gc.private)
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=m.user_id) OR (b.blocked_id=$2 AND b.blocker_id=m.user_id))
 AND (c.type<>'direct' OR NOT EXISTS(SELECT 1 FROM conversation_members peer JOIN user_blocks b ON
 (b.blocker_id=$2 AND b.blocked_id=peer.user_id) OR (b.blocked_id=$2 AND b.blocker_id=peer.user_id)
 WHERE peer.conversation_id=c.id AND peer.user_id<>$2))`

func (s *server) saveSourceMessage(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	source, ok := parseID(w, r.PathValue("sourceId"))
	if !ok {
		return
	}
	var body struct {
		Kind string `json:"kind"`
	}
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 2048))
	dec.DisallowUnknownFields()
	if err := dec.Decode(&body); err != nil && !errors.Is(err, io.EOF) {
		httpx.Error(w, 400, "invalid saved kind")
		return
	}
	if dec.Decode(&struct{}{}) != io.EOF || body.Kind != "" && !validSavedKind(body.Kind) {
		httpx.Error(w, 400, "invalid saved kind")
		return
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "cannot save message")
		return
	}
	defer tx.Rollback(ctx)
	c, err := ensureSavedConversation(ctx, tx, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "cannot save message")
		return
	}
	if !s.savedRoomUnlocked(w, r, tx, c.ID, claims.UserID, claims) {
		return
	}
	var text, sourceKind string
	err = tx.QueryRow(ctx, "SELECT m.text,m.kind"+savedSourceAccessSQL+" FOR SHARE OF m", source, claims.UserID, false).Scan(&text, &sourceKind)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "message not found")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot save message")
		return
	}
	kind := body.Kind
	if kind == "" {
		var hasFile bool
		if err = tx.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM message_attachments WHERE message_id=$1)", source).Scan(&hasFile); err != nil {
			httpx.Error(w, 503, "cannot save message")
			return
		}
		kind = "note"
		if hasFile {
			kind = "file"
		}
		if sourceKind == "location" || sourceKind == "live_location" {
			kind = "location"
		}
	}
	var id int64
	err = tx.QueryRow(ctx, `INSERT INTO messages(conversation_id,user_id,text,saved_kind,saved_source_id,kind)
 VALUES($1,$2,$3,$4,$5,CASE WHEN $6 IN ('sticker','sticker_vi') THEN $6 ELSE 'text' END) ON CONFLICT(conversation_id,saved_source_id) WHERE saved_source_id IS NOT NULL AND deleted_at IS NULL DO NOTHING RETURNING id`, c.ID, claims.UserID, text, kind, source, sourceKind).Scan(&id)
	status := 201
	if errors.Is(err, pgx.ErrNoRows) {
		status = 200
		err = tx.QueryRow(ctx, "SELECT id FROM messages WHERE conversation_id=$1 AND saved_source_id=$2 AND deleted_at IS NULL", c.ID, source).Scan(&id)
	} else if err == nil {
		rows, e := tx.Query(ctx, "SELECT storage_ref FROM message_attachments WHERE message_id=$1", source)
		if e != nil {
			httpx.Error(w, 503, "cannot save message")
			return
		}
		var attachments []mediax.Attachment
		for rows.Next() {
			var a mediax.Attachment
			if e = rows.Scan(&a.StorageRef); e != nil {
				break
			}
			attachments = append(attachments, a)
		}
		rows.Close()
		if e != nil || rows.Err() != nil {
			httpx.Error(w, 503, "cannot save message")
			return
		}
		if e = checkExpiryMedia(ctx, tx, attachments); e != nil {
			if errors.Is(e, errExpiredMedia) {
				httpx.Error(w, 409, "expired attachment cannot be reused")
			} else {
				httpx.Error(w, 503, "cannot save message")
			}
			return
		}
		_, err = tx.Exec(ctx, `INSERT INTO message_attachments(message_id,storage_ref,original_name,content_type,size_bytes,kind,position)
 SELECT $1,storage_ref,original_name,content_type,size_bytes,kind,position FROM message_attachments WHERE message_id=$2`, id, source)
	}
	if err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "cannot save message")
		return
	}
	result, err := s.loadMessage(ctx, id, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "cannot load saved message")
		return
	}
	s.publishConversationEvent(ctx, []int64{claims.UserID}, realtimeEvent{Type: "conversation.updated", ConversationID: c.ID})
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, status, result)
}

func (s *server) openSavedSource(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var source int64
	err := s.db.QueryRow(ctx, `SELECT m.saved_source_id FROM messages m JOIN conversations c ON c.id=m.conversation_id
 JOIN conversation_members cm ON cm.conversation_id=c.id AND cm.user_id=$2
 WHERE m.id=$1 AND c.saved_owner_id=$2 AND m.deleted_at IS NULL AND m.saved_source_id IS NOT NULL
 AND m.id>cm.cleared_through_message_id AND (cm.locked_at IS NULL OR $3::boolean)`, id, claims.UserID, s.isChatLockUnlocked(ctx, claims)).Scan(&source)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "message not found")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot verify source")
		return
	}
	var room int64
	err = s.db.QueryRow(ctx, "SELECT m.conversation_id"+savedSourceAccessSQL, source, claims.UserID, s.isChatLockUnlocked(ctx, claims)).Scan(&room)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "message not found")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot verify source")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, map[string]int64{"conversationId": room, "messageId": source})
}

type savedImportItem struct {
	ID   string `json:"id"`
	Text string `json:"text"`
	Kind string `json:"kind"`
}

// A savepoint lets the existing ordered path diagnose a failed bulk operation,
// preserving conflict/error precedence without committing a partial import.
func tryBulkSavedImport(ctx context.Context, tx pgx.Tx, room, user int64, items []savedImportItem) (int, bool, error) {
	const maxBulkBytes = 16 << 10
	size := 0
	for _, item := range items {
		size += len(item.ID) + len(item.Text) + len(item.Kind)
		if size > maxBulkBytes || strings.IndexByte(item.ID, 0) >= 0 || strings.IndexByte(item.Text, 0) >= 0 {
			return 0, false, nil
		}
	}
	// Large payloads use the original path to avoid allocating a second large JSON buffer.
	payload, err := json.Marshal(items)
	if err != nil || len(payload) > maxBulkBytes {
		return 0, false, nil
	}
	bulk, err := tx.Begin(ctx)
	if err != nil {
		return 0, false, err
	}
	defer bulk.Rollback(ctx)
	tag, err := bulk.Exec(ctx, `INSERT INTO messages(conversation_id,user_id,text,client_id,request_fingerprint,saved_kind)
 SELECT $1,$2,v.item->>'text','si-'||left(encode(sha256(convert_to(v.item->>'id','UTF8')),'hex'),60),
 encode(sha256(convert_to(v.item->>'kind','UTF8')||decode('00','hex')||convert_to(v.item->>'text','UTF8')),'hex'),v.item->>'kind'
 FROM jsonb_array_elements($3::jsonb) WITH ORDINALITY v(item,ord)
 ORDER BY v.ord ON CONFLICT(user_id,client_id) WHERE client_id IS NOT NULL DO NOTHING`, room, user, payload)
	added := int(tag.RowsAffected())
	same := added == len(items)
	if err == nil && !same {
		// This separate read-committed statement sees a row that won a concurrent conflict.
		err = bulk.QueryRow(ctx, `WITH input AS MATERIALIZED (
 SELECT 'si-'||left(encode(sha256(convert_to(v.item->>'id','UTF8')),'hex'),60) AS client_id,
 encode(sha256(convert_to(v.item->>'kind','UTF8')||decode('00','hex')||convert_to(v.item->>'text','UTF8')),'hex') AS fingerprint
 FROM jsonb_array_elements($3::jsonb) v(item)
 )
 SELECT NOT EXISTS(SELECT 1 FROM input v
 LEFT JOIN messages m ON m.user_id=$2 AND m.client_id=v.client_id
 WHERE m.id IS NULL OR m.conversation_id<>$1 OR m.request_fingerprint IS DISTINCT FROM v.fingerprint)`, room, user, payload).Scan(&same)
	}
	if err != nil || !same {
		return 0, false, bulk.Rollback(ctx)
	}
	if err := bulk.Commit(ctx); err != nil {
		return 0, false, err
	}
	return added, true, nil
}

func (s *server) importSavedMessages(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	var body struct {
		Items []savedImportItem `json:"items"`
	}
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 512<<10))
	dec.DisallowUnknownFields()
	if dec.Decode(&body) != nil || dec.Decode(&struct{}{}) != io.EOF || len(body.Items) < 1 || len(body.Items) > 100 {
		httpx.Error(w, 400, "invalid saved import")
		return
	}
	for i := range body.Items {
		item := &body.Items[i]
		item.Text = strings.TrimSpace(item.Text)
		item.ID = strings.TrimSpace(item.ID)
		if item.Kind == "" {
			item.Kind = "note"
		}
		if item.ID == "" || len(item.ID) > 120 || !utf8.ValidString(item.Text) || item.Text == "" || len(item.Text) > 4000 || !validSavedKind(item.Kind) || item.Kind == "file" {
			httpx.Error(w, 400, "invalid saved import item")
			return
		}
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "cannot import saved messages")
		return
	}
	defer tx.Rollback(ctx)
	c, err := ensureSavedConversation(ctx, tx, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "cannot import saved messages")
		return
	}
	if !s.savedRoomUnlocked(w, r, tx, c.ID, claims.UserID, claims) {
		return
	}
	added, bulkDone := 0, false
	if len(body.Items) >= 16 {
		added, bulkDone, err = tryBulkSavedImport(ctx, tx, c.ID, claims.UserID, body.Items)
		if err != nil {
			httpx.Error(w, 503, "cannot import saved messages")
			return
		}
	}
	if !bulkDone {
		for _, item := range body.Items {
			key := sha256.Sum256([]byte(item.ID))
			clientID := "si-" + hex.EncodeToString(key[:])[:60]
			h := sha256.Sum256([]byte(item.Kind + "\x00" + item.Text))
			fingerprint := hex.EncodeToString(h[:])
			tag, err := tx.Exec(ctx, `INSERT INTO messages(conversation_id,user_id,text,client_id,request_fingerprint,saved_kind)
 VALUES($1,$2,$3,$4,$5,$6) ON CONFLICT(user_id,client_id) WHERE client_id IS NOT NULL DO NOTHING`, c.ID, claims.UserID, item.Text, clientID, fingerprint, item.Kind)
			if err != nil {
				httpx.Error(w, 503, "cannot import saved messages")
				return
			}
			if tag.RowsAffected() == 1 {
				added++
				continue
			}
			var same bool
			if err = tx.QueryRow(ctx, "SELECT conversation_id=$1 AND request_fingerprint=$4 FROM messages WHERE user_id=$2 AND client_id=$3", c.ID, claims.UserID, clientID, fingerprint).Scan(&same); err != nil || !same {
				httpx.Error(w, 409, "import id already used")
				return
			}
		}
	}
	if err = tx.Commit(ctx); err != nil {
		httpx.Error(w, 503, "cannot import saved messages")
		return
	}
	if added > 0 {
		s.publishConversationEvent(ctx, []int64{claims.UserID}, realtimeEvent{Type: "conversation.updated", ConversationID: c.ID})
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, map[string]any{"conversationId": c.ID, "imported": added, "duplicates": len(body.Items) - added})
}
