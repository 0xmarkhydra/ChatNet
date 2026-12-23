package main

import (
	"context"
	"crypto/rand"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/config"
	"chatnet/internal/database"
	"chatnet/internal/httpx"
	"chatnet/internal/onesignalx"
	"chatnet/internal/ratelimit"
	"chatnet/internal/redisx"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/livekit/protocol/auth"
	lk "github.com/livekit/protocol/livekit"
	"github.com/redis/go-redis/v9"
)

const (
	liveKitTokenTTL = 5 * time.Minute
	cryptoRelayTTL  = 2 * time.Hour
	ringTimeout     = 75 * time.Second
	// Cap simultaneous media participants to bound fan-out and E2EE key distribution.
	// Larger groups can still invite all eligible members; the first 32 may join.
	maxCallParticipants = 32
)

type server struct {
	db               *pgxpool.Pool
	redis            *redis.Client
	jwtSecret        string
	liveKitURL       string
	liveKitAPIKey    string
	liveKitAPISecret string
	webURL           string
	chatURL          string
	push             *onesignalx.Client
	limiter          ratelimit.Limiter
}

type callSession struct {
	ID             string     `json:"id"`
	ConversationID int64      `json:"conversationId"`
	CreatedBy      int64      `json:"createdBy"`
	MediaType      string     `json:"mediaType"`
	Status         string     `json:"status"`
	RoomName       string     `json:"-"`
	CreatedAt      time.Time  `json:"createdAt"`
	StartedAt      *time.Time `json:"startedAt,omitempty"`
	EndedAt        *time.Time `json:"endedAt,omitempty"`
}

type membership struct {
	ConversationType string
	Role             string
}

type participant struct {
	UserID     int64      `json:"userId"`
	Role       string     `json:"role"`
	InvitedAt  time.Time  `json:"invitedAt"`
	JoinedAt   *time.Time `json:"joinedAt,omitempty"`
	LeftAt     *time.Time `json:"leftAt,omitempty"`
	DeclinedAt *time.Time `json:"declinedAt,omitempty"`
}

type callView struct {
	callSession
	Role       string `json:"role"`
	Joined     bool   `json:"joined"`
	Incoming   bool   `json:"incoming"`
	CanEnd     bool   `json:"canEnd"`
	E2EEReady  bool   `json:"e2eeReady"`
	Configured bool   `json:"configured"`
}

type callEvent struct {
	Type           string       `json:"type"`
	ConversationID int64        `json:"conversationId"`
	CallID         string       `json:"callId"`
	Call           *callSession `json:"call,omitempty"`
}

type publicJWK struct {
	Kty string `json:"kty"`
	Crv string `json:"crv"`
	X   string `json:"x"`
	Y   string `json:"y"`
}

type publicKeyRecord struct {
	UserID    int64     `json:"userId"`
	PublicKey publicJWK `json:"publicKey"`
	UpdatedAt time.Time `json:"updatedAt"`
}

type keyEnvelope struct {
	SenderUserID    int64     `json:"senderUserId"`
	RecipientUserID int64     `json:"recipientUserId"`
	Generation      string    `json:"generation"`
	IV              string    `json:"iv"`
	Ciphertext      string    `json:"ciphertext"`
	UpdatedAt       time.Time `json:"updatedAt"`
}

type bearerTransport struct {
	base  http.RoundTripper
	token string
}

func (t bearerTransport) RoundTrip(req *http.Request) (*http.Response, error) {
	clone := req.Clone(req.Context())
	clone.Header = req.Header.Clone()
	clone.Header.Set("Authorization", "Bearer "+t.token)
	return t.base.RoundTrip(clone)
}

func main() {
	if err := run(); err != nil {
		log.Fatal(err)
	}
}

func run() error {
	ctx := context.Background()
	db, err := database.Open(ctx, config.Env("DATABASE_URL", "postgres://chatnet:chatnet@localhost:5432/chatnet?sslmode=disable"))
	if err != nil {
		return err
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		return err
	}

	rdb, err := redisx.Open(ctx)
	if err != nil {
		return err
	}
	defer rdb.Close()

	s := &server{
		db:               db,
		redis:            rdb,
		jwtSecret:        config.Env("JWT_SECRET", "dev-secret-change-me"),
		liveKitURL:       strings.TrimSpace(config.Env("LIVEKIT_URL", "")),
		liveKitAPIKey:    strings.TrimSpace(config.Env("LIVEKIT_API_KEY", "")),
		liveKitAPISecret: strings.TrimSpace(config.Env("LIVEKIT_API_SECRET", "")),
		webURL:           strings.TrimRight(config.Env("CHATNET_WEB_URL", "https://chat.codelocal.cloud"), "/"),
		chatURL:          strings.TrimSpace(config.Env("CHAT_URL", "http://127.0.0.1:8082")),
		push:             onesignalx.New(config.Env("ONESIGNAL_APP_ID", ""), config.Env("ONESIGNAL_REST_API_KEY", "")),
	}
	s.limiter.Redis = rdb

	mux := s.routes()

	port := config.Env("PORT", "8085")
	httpServer := &http.Server{
		Addr:              ":" + port,
		Handler:           mux,
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       15 * time.Second,
		WriteTimeout:      15 * time.Second,
		IdleTimeout:       60 * time.Second,
	}
	log.Printf("call service listening on :%s", port)
	return httpx.RunServer(httpServer, s.reapExpiredCalls, s.runCallbackReminders, s.processCallRevocations, diagnoseGeminiLiveOnBoot)
}

func (s *server) routes() *http.ServeMux {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /ready", httpx.Ready(s.db, s.redis))
	mux.HandleFunc("GET /health", s.health)
	mux.Handle("POST /api/calls", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.createCall)))
	mux.Handle("GET /api/calls/current", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.currentCalls)))
	mux.Handle("GET /api/calls/history", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.callHistory)))
	mux.Handle("GET /api/calls/{id}", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.getCall)))
	mux.Handle("GET /api/calls/{id}/participants", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.listParticipants)))
	mux.Handle("POST /api/calls/{id}/join", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.joinCall)))
	mux.Handle("POST /api/calls/{id}/invite", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.inviteCall)))
	mux.Handle("GET /api/calls/translation/languages", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.callTranslationLanguages)))
	mux.Handle("GET /api/calls/translation/settings", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.getCallTranslationSettings)))
	mux.Handle("PUT /api/calls/translation/settings", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.putCallTranslationSettings)))
	mux.Handle("GET /api/calls/{id}/translation-consent", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.getCallTranslationConsent)))
	mux.Handle("POST /api/calls/{id}/translation-consent", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.setCallTranslationConsent)))
	mux.Handle("POST /api/calls/{id}/translation-session", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.createCallTranslationSession)))
	mux.HandleFunc("GET /api/calls/{id}/translation-stream", s.streamCallTranslation)
	mux.Handle("POST /api/calls/interpretation/session", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.createInterpretationSession)))
	mux.HandleFunc("GET /api/calls/interpretation/stream", s.streamInterpretation)
	mux.Handle("POST /api/calls/{id}/decline", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.declineCall)))
	mux.Handle("PUT /api/calls/{id}/reminder", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.putCallbackReminder)))
	mux.Handle("DELETE /api/calls/{id}/reminder", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.deleteCallbackReminder)))
	mux.Handle("POST /api/calls/{id}/leave", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.leaveCall)))
	mux.Handle("POST /api/calls/{id}/end", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.endCall)))
	mux.Handle("POST /api/calls/{id}/e2ee/public-key", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.putPublicKey)))
	mux.Handle("GET /api/calls/{id}/e2ee/public-keys", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.listPublicKeys)))
	mux.Handle("POST /api/calls/{id}/e2ee/envelopes", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.putEnvelope)))
	mux.Handle("GET /api/calls/{id}/e2ee/envelope", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.getEnvelope)))

	return mux
}

func (s *server) health(w http.ResponseWriter, _ *http.Request) {
	configured := s.liveKitConfigured()
	httpx.JSON(w, http.StatusOK, map[string]any{
		"status":            "ok",
		"service":           "call",
		"ready":             configured,
		"livekitConfigured": configured,
	})
}

// A direct call must never be created or resumed across a blocked pair.
func (s *server) blockedPair(ctx context.Context, a, b int64) (bool, error) {
	var blocked bool
	err := s.db.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM user_blocks ub WHERE
        (ub.blocker_id=$1 AND ub.blocked_id=$2) OR (ub.blocker_id=$2 AND ub.blocked_id=$1))`, a, b).Scan(&blocked)
	return blocked, err
}

func (s *server) createCall(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	if !s.liveKitConfigured() {
		httpx.Error(w, http.StatusServiceUnavailable, "secure calling is not configured")
		return
	}
	if !s.allow(w, r, "call-create", claims.UserID, 10, time.Minute) {
		return
	}

	var body struct {
		ConversationID int64  `json:"conversationId"`
		MediaType      string `json:"mediaType"`
	}
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 8<<10))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&body) != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid body")
		return
	}
	body.MediaType = strings.ToLower(strings.TrimSpace(body.MediaType))
	if body.ConversationID <= 0 || (body.MediaType != "audio" && body.MediaType != "video") {
		httpx.Error(w, http.StatusBadRequest, "conversationId and mediaType=audio|video are required")
		return
	}
	creatorMember, err := s.membership(r.Context(), body.ConversationID, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusForbidden, "not a conversation member")
		return
	}

	members, err := s.conversationMembers(r.Context(), body.ConversationID)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot load call participants")
		return
	}
	// A group call can still reach C when A blocks B: exclude B from A's invite.
	eligible := make([]participant, 0, len(members))
	for _, item := range members {
		if item.UserID != claims.UserID {
			blocked, err := s.blockedPair(r.Context(), claims.UserID, item.UserID)
			if err != nil {
				httpx.Error(w, http.StatusServiceUnavailable, "cannot verify call privacy")
				return
			}
			if blocked {
				continue
			}
		}
		eligible = append(eligible, item)
	}
	members = eligible
	if len(members) < 2 {
		httpx.Error(w, http.StatusConflict, "call requires at least two unblocked members")
		return
	}

	callID, err := secureID("call_", 16)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot create call")
		return
	}
	roomName, err := secureID("cn_", 16)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot create call")
		return
	}

	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot create call")
		return
	}
	defer tx.Rollback(r.Context())

	var call callSession
	err = tx.QueryRow(r.Context(), `
		INSERT INTO call_sessions(id,conversation_id,created_by,media_type,status,livekit_room)
		VALUES($1,$2,$3,$4,'ringing',$5)
		ON CONFLICT DO NOTHING
		RETURNING id,conversation_id,created_by,media_type,status,livekit_room,created_at,started_at,ended_at`,
		callID, body.ConversationID, claims.UserID, body.MediaType, roomName,
	).Scan(
		&call.ID, &call.ConversationID, &call.CreatedBy, &call.MediaType, &call.Status,
		&call.RoomName, &call.CreatedAt, &call.StartedAt, &call.EndedAt,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, http.StatusConflict, "conversation already has an active call")
		return
	}
	if err != nil {
		log.Printf("create call failed user=%d conversation=%d: %v", claims.UserID, body.ConversationID, err)
		httpx.Error(w, http.StatusInternalServerError, "cannot create call")
		return
	}

	memberIDs := make([]int64, 0, len(members))
	roles := make([]string, 0, len(members))
	for _, item := range members {
		role := "participant"
		if item.UserID == claims.UserID {
			role = "host"
		} else if item.Role == "owner" || item.Role == "admin" {
			role = "cohost"
		}
		memberIDs = append(memberIDs, item.UserID)
		roles = append(roles, role)
	}
	if _, err := tx.Exec(r.Context(), `
		INSERT INTO call_participants(call_id,user_id,role,joined_at,left_at,declined_at)
		SELECT $1,m.user_id,m.role,CASE WHEN m.user_id=$4 THEN NOW() ELSE NULL END,NULL,NULL
		FROM unnest($2::bigint[],$3::text[]) AS m(user_id,role)`, call.ID, memberIDs, roles, claims.UserID); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot invite call participants")
		return
	}
	if err := tx.Commit(r.Context()); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot create call")
		return
	}

	s.publishCallEvent(r.Context(), memberIDs, "call.created", call)
	recipients := make([]int64, 0, len(memberIDs)-1)
	for _, id := range memberIDs {
		if id != claims.UserID {
			recipients = append(recipients, id)
		}
	}
	s.sendPushAsync(recipients, onesignalx.Notification{
		Title:      "ChatNet",
		MessageKey: "call." + body.MediaType,
		URL:        fmt.Sprintf("%s/?conversation=%d&call=%s", s.webURL, body.ConversationID, url.QueryEscape(call.ID)),
		Data: map[string]any{
			"type": "call.created", "callId": call.ID, "conversationId": body.ConversationID, "mediaType": body.MediaType,
		},
	})

	_ = creatorMember
	httpx.JSON(w, http.StatusCreated, call)
}

const currentCallsSQL = `
	SELECT cs.id,cs.conversation_id,cs.created_by,cs.media_type,cs.status,cs.livekit_room,
	       cs.created_at,cs.started_at,cs.ended_at,cp.role,cp.joined_at,
	       c.type,cm.role
	FROM call_sessions cs
	JOIN call_participants cp ON cp.call_id=cs.id AND cp.user_id=$1
	JOIN conversations c ON c.id=cs.conversation_id
	JOIN conversation_members cm ON cm.conversation_id=cs.conversation_id AND cm.user_id=$1
	WHERE cs.status IN ('ringing','active') AND cp.declined_at IS NULL AND cp.left_at IS NULL
      AND (c.type <> 'direct' OR NOT EXISTS(
        SELECT 1 FROM conversation_members other JOIN user_blocks b ON
        (b.blocker_id=$1 AND b.blocked_id=other.user_id) OR
        (b.blocked_id=$1 AND b.blocker_id=other.user_id)
        WHERE other.conversation_id=c.id AND other.user_id<>$1))
	ORDER BY cs.created_at DESC
	LIMIT 20`

func (s *server) currentCalls(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	rows, err := s.db.Query(r.Context(), currentCallsSQL, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load calls")
		return
	}
	defer rows.Close()

	items := []callView{}
	for rows.Next() {
		var call callSession
		var role, conversationType, memberRole string
		var joinedAt *time.Time
		if rows.Scan(&call.ID, &call.ConversationID, &call.CreatedBy, &call.MediaType, &call.Status, &call.RoomName,
			&call.CreatedAt, &call.StartedAt, &call.EndedAt, &role, &joinedAt, &conversationType, &memberRole) != nil {
			continue
		}
		items = append(items, callView{
			callSession: call,
			Role:        role, Joined: joinedAt != nil,
			Incoming:   call.CreatedBy != claims.UserID && joinedAt == nil,
			CanEnd:     conversationType == "direct" || call.CreatedBy == claims.UserID || memberRole == "owner" || memberRole == "admin",
			E2EEReady:  s.redis.Exists(r.Context(), publicKeyRedisKey(call.ID, claims.UserID)).Val() > 0,
			Configured: s.liveKitConfigured(),
		})
	}
	httpx.JSON(w, http.StatusOK, items)
}

// callHistory exposes finished calls only within conversations the user can still access.
func (s *server) callHistory(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	w.Header().Set("Cache-Control", "private, no-store")
	params := r.URL.Query()
	modern := params.Has("conversationId") || params.Has("missed") || params.Has("limit") || params.Has("before") || params.Has("beforeId")
	var conversation int64
	var err error
	if params.Has("conversationId") {
		conversation, err = strconv.ParseInt(params.Get("conversationId"), 10, 64)
		if err != nil || conversation < 1 {
			httpx.Error(w, 400, "invalid conversationId")
			return
		}
	}
	missedOnly := false
	if params.Has("missed") {
		switch params.Get("missed") {
		case "true":
			missedOnly = true
		case "false":
		default:
			httpx.Error(w, 400, "invalid missed filter")
			return
		}
	}
	limit := 100
	if params.Has("limit") {
		limit, err = strconv.Atoi(params.Get("limit"))
		if err != nil || limit < 1 || limit > 100 {
			httpx.Error(w, 400, "invalid limit")
			return
		}
	}
	var before *time.Time
	beforeID := params.Get("beforeId")
	if params.Has("before") != params.Has("beforeId") {
		httpx.Error(w, 400, "cursor requires before and beforeId")
		return
	}
	if params.Has("before") {
		v, e := time.Parse(time.RFC3339Nano, params.Get("before"))
		if e != nil || v.IsZero() || beforeID == "" || len(beforeID) > 40 || strings.ContainsRune(beforeID, 0) {
			httpx.Error(w, 400, "invalid cursor")
			return
		}
		before = &v
	}
	const missedSQL = `(cs.created_by<>$1 AND cp.joined_at IS NULL AND cp.declined_at IS NULL)`
	const visibleSQL = `
		FROM call_sessions cs
		JOIN call_participants cp ON cp.call_id=cs.id AND cp.user_id=$1
		JOIN conversations c ON c.id=cs.conversation_id
		JOIN conversation_members cm ON cm.conversation_id=c.id AND cm.user_id=$1
		WHERE cs.status IN ('ended','cancelled')
		  AND ($2::bigint=0 OR cs.conversation_id=$2)
		  AND (c.type <> 'direct' OR NOT EXISTS (
		    SELECT 1 FROM conversation_members other
		    JOIN user_blocks b ON (b.blocker_id=$1 AND b.blocked_id=other.user_id)
		      OR (b.blocked_id=$1 AND b.blocker_id=other.user_id)
		    WHERE other.conversation_id=c.id AND other.user_id<>$1))`
	rows, err := s.db.Query(r.Context(), `
		SELECT cs.id,cs.conversation_id,cs.created_by,cs.media_type,cs.status,
		       cs.created_at,cs.started_at,cs.ended_at,
		       cp.joined_at IS NOT NULL,cp.declined_at IS NOT NULL,c.type='group',
		       (SELECT COUNT(*) FROM call_participants other
		        WHERE other.call_id=cs.id AND other.joined_at IS NOT NULL)
		`+visibleSQL+`
		  AND (NOT $3::boolean OR `+missedSQL+`)
		  AND ($4::timestamptz IS NULL OR (cs.created_at,cs.id)<($4::timestamptz,$5::varchar))
		ORDER BY cs.created_at DESC,cs.id DESC LIMIT $6`, claims.UserID, conversation, missedOnly, before, beforeID, limit+1)
	if err != nil {
		httpx.Error(w, 500, "cannot load call history")
		return
	}
	defer rows.Close()
	type historyEntry struct {
		callSession
		Joined           bool   `json:"joined"`
		Declined         bool   `json:"declined"`
		IsGroup          bool   `json:"isGroup"`
		ParticipantCount int64  `json:"participantCount"`
		Missed           *bool  `json:"missed,omitempty"`
		DurationSeconds  *int64 `json:"durationSeconds,omitempty"`
	}
	items := []historyEntry{}
	for rows.Next() {
		var item historyEntry
		if err = rows.Scan(&item.ID, &item.ConversationID, &item.CreatedBy, &item.MediaType, &item.Status, &item.CreatedAt, &item.StartedAt, &item.EndedAt, &item.Joined, &item.Declined, &item.IsGroup, &item.ParticipantCount); err != nil {
			httpx.Error(w, 500, "cannot load call history")
			return
		}
		if modern {
			missed := item.CreatedBy != claims.UserID && !item.Joined && !item.Declined
			var seconds int64
			if item.Joined && item.StartedAt != nil && item.EndedAt != nil && item.EndedAt.After(*item.StartedAt) {
				seconds = int64(item.EndedAt.Sub(*item.StartedAt) / time.Second)
			}
			item.Missed = &missed
			item.DurationSeconds = &seconds
		}
		items = append(items, item)
	}
	if rows.Err() != nil {
		httpx.Error(w, 500, "cannot load call history")
		return
	}
	rows.Close()
	var nextBefore *time.Time
	var nextBeforeID *string
	if len(items) > limit {
		items = items[:limit]
		last := items[len(items)-1]
		nextBefore = &last.CreatedAt
		nextBeforeID = &last.ID
	}
	if !modern {
		httpx.JSON(w, 200, items)
		return
	}
	// Missed count is scoped to the selected conversation/access filter, never to a page.
	var missedCount int64
	if err = s.db.QueryRow(r.Context(), "SELECT count(*) "+visibleSQL+" AND "+missedSQL, claims.UserID, conversation).Scan(&missedCount); err != nil {
		httpx.Error(w, 500, "cannot load call history count")
		return
	}
	httpx.JSON(w, 200, map[string]any{"calls": items, "missedCount": missedCount, "nextBefore": nextBefore, "nextBeforeId": nextBeforeID})
}

func (s *server) getCall(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	call, member, err := s.authorizedCall(r.Context(), strings.TrimSpace(r.PathValue("id")), claims.UserID)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, http.StatusNotFound, "call not found")
		return
	}
	if err != nil || member.Role == "" {
		httpx.Error(w, http.StatusForbidden, "not allowed to access this call")
		return
	}
	httpx.JSON(w, http.StatusOK, call)
}

func (s *server) listParticipants(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	call, _, err := s.authorizedCall(r.Context(), strings.TrimSpace(r.PathValue("id")), claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusForbidden, "not allowed to access this call")
		return
	}
	rows, err := s.db.Query(r.Context(), `
		SELECT user_id,role,invited_at,joined_at,left_at,declined_at
		FROM call_participants WHERE call_id=$1 ORDER BY invited_at,user_id`, call.ID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load call participants")
		return
	}
	defer rows.Close()
	items := []participant{}
	for rows.Next() {
		var item participant
		if rows.Scan(&item.UserID, &item.Role, &item.InvitedAt, &item.JoinedAt, &item.LeftAt, &item.DeclinedAt) == nil {
			items = append(items, item)
		}
	}
	httpx.JSON(w, http.StatusOK, items)
}

func (s *server) joinCall(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	if !s.allow(w, r, "call-join", claims.UserID, 30, time.Minute) {
		return
	}
	if !s.liveKitConfigured() {
		httpx.Error(w, http.StatusServiceUnavailable, "secure calling is not configured")
		return
	}

	call, member, err := s.authorizedCall(r.Context(), strings.TrimSpace(r.PathValue("id")), claims.UserID)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, http.StatusNotFound, "call not found")
		return
	}
	if err != nil || member.Role == "" {
		httpx.Error(w, http.StatusForbidden, "not allowed to join this call")
		return
	}
	if call.Status != "ringing" && call.Status != "active" {
		httpx.Error(w, http.StatusConflict, "call is no longer active")
		return
	}

	role, declined, err := s.callParticipantRole(r.Context(), call.ID, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusForbidden, "not invited to this call")
		return
	}
	if declined {
		httpx.Error(w, http.StatusConflict, "call invitation was declined")
		return
	}
	// Serialize simultaneous joins to prevent blocked users joining the same
	// LiveKit room even when different service instances handle the requests.
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot verify call privacy")
		return
	}
	defer tx.Rollback(r.Context())
	if _, err := tx.Exec(r.Context(), "SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", call.ID); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot verify call privacy")
		return
	}
	var stillAllowed bool
	err = tx.QueryRow(r.Context(), `SELECT EXISTS(
		SELECT 1 FROM call_sessions cs
		JOIN conversations c ON c.id=cs.conversation_id
		JOIN conversation_members cm ON cm.conversation_id=cs.conversation_id AND cm.user_id=$2
		WHERE cs.id=$1 AND cs.status IN ('ringing','active')
		  AND (c.type<>'direct' OR NOT EXISTS(
		    SELECT 1 FROM conversation_members other JOIN user_blocks b ON
		      (b.blocker_id=$2 AND b.blocked_id=other.user_id) OR
		      (b.blocked_id=$2 AND b.blocker_id=other.user_id)
		    WHERE other.conversation_id=c.id AND other.user_id<>$2
		  ))
	)`, call.ID, claims.UserID).Scan(&stillAllowed)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot verify call privacy")
		return
	}
	if !stillAllowed {
		httpx.Error(w, http.StatusForbidden, "not allowed to join this call")
		return
	}
	var conflict bool
	err = tx.QueryRow(r.Context(), `SELECT EXISTS(
      SELECT 1 FROM call_participants cp JOIN user_blocks b ON
        (b.blocker_id=$2 AND b.blocked_id=cp.user_id) OR
        (b.blocked_id=$2 AND b.blocker_id=cp.user_id)
      WHERE cp.call_id=$1 AND cp.user_id<>$2 AND cp.joined_at IS NOT NULL
        AND cp.left_at IS NULL AND cp.declined_at IS NULL)`, call.ID, claims.UserID).Scan(&conflict)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot verify call privacy")
		return
	}
	if conflict {
		httpx.Error(w, http.StatusForbidden, "blocked participants cannot join the same call")
		return
	}
	// The same transaction lock guards the last slot across service instances.
	// Rejoining an existing active identity does not consume another slot.
	var others int
	err = tx.QueryRow(r.Context(), `SELECT COUNT(*) FROM call_participants
		WHERE call_id=$1 AND user_id<>$2 AND joined_at IS NOT NULL
		AND left_at IS NULL AND declined_at IS NULL`, call.ID, claims.UserID).Scan(&others)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot check call capacity")
		return
	}
	if others >= maxCallParticipants {
		httpx.Error(w, http.StatusConflict, "call participant limit reached")
		return
	}
	// Only admitted participants can change their previous translation consent.
	if err := s.revokeCallTranslationConsent(r.Context(), call.ID, claims.UserID); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "call consent unavailable")
		return
	}
	tag, err := tx.Exec(r.Context(), `
        UPDATE call_participants SET joined_at=COALESCE(joined_at,NOW()),left_at=NULL
        WHERE call_id=$1 AND user_id=$2 AND declined_at IS NULL`, call.ID, claims.UserID)
	if err != nil || tag.RowsAffected() == 0 || tx.Commit(r.Context()) != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot join call")
		return
	}
	if claims.UserID != call.CreatedBy {
		_, _ = s.db.Exec(r.Context(), `
			UPDATE call_sessions SET status='active',started_at=COALESCE(started_at,NOW())
			WHERE id=$1 AND status='ringing'`, call.ID)
		call.Status = "active"
	}

	identity := participantIdentity(claims.UserID)
	token, err := s.liveKitJoinToken(call.RoomName, identity)
	if err != nil {
		log.Printf("issue livekit token failed call=%s user=%d: %v", call.ID, claims.UserID, err)
		httpx.Error(w, http.StatusInternalServerError, "cannot issue call credentials")
		return
	}

	s.publishCallEvent(r.Context(), s.callUserIDs(r.Context(), call.ID), "call.updated", call)
	httpx.JSON(w, http.StatusOK, map[string]any{
		"callId":              call.ID,
		"serverUrl":           s.liveKitURL,
		"token":               token,
		"roomName":            call.RoomName,
		"participantIdentity": identity,
		"role":                role,
		"e2eeRequired":        true,
		"expiresInSeconds":    int(liveKitTokenTTL.Seconds()),
	})
}

func (s *server) leaveCall(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	call, member, err := s.authorizedCall(r.Context(), strings.TrimSpace(r.PathValue("id")), claims.UserID)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, http.StatusNotFound, "call not found")
		return
	}
	if err != nil {
		httpx.Error(w, http.StatusForbidden, "not allowed to access this call")
		return
	}
	if member.ConversationType == "direct" && (call.Status == "ringing" || call.Status == "active") {
		if err := s.finishCall(r.Context(), &call, "ended"); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot leave call")
			return
		}
		s.afterCallFinished(r.Context(), call)
		httpx.JSON(w, http.StatusOK, map[string]any{"ok": true})
		return
	}
	if err := s.markParticipantLeftAndQueue(r.Context(), call, claims.UserID, false); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot leave call")
		return
	}
	s.publishCallEvent(r.Context(), s.callUserIDs(r.Context(), call.ID), "call.updated", call)
	httpx.JSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (s *server) endCall(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	call, member, err := s.authorizedCall(r.Context(), strings.TrimSpace(r.PathValue("id")), claims.UserID)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, http.StatusNotFound, "call not found")
		return
	}
	if err != nil {
		httpx.Error(w, http.StatusForbidden, "not allowed to access this call")
		return
	}
	canEnd := member.ConversationType == "direct" || claims.UserID == call.CreatedBy || member.Role == "owner" || member.Role == "admin"
	if !canEnd {
		httpx.Error(w, http.StatusForbidden, "only the call host or group admin can end this call")
		return
	}
	if call.Status == "ended" || call.Status == "cancelled" {
		httpx.JSON(w, http.StatusOK, call)
		return
	}
	if err := s.finishCall(r.Context(), &call, "ended"); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot end call")
		return
	}
	s.afterCallFinished(r.Context(), call)
	httpx.JSON(w, http.StatusOK, call)
}

func (s *server) finishCall(ctx context.Context, call *callSession, status string) error {
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)
	if _, err := tx.Exec(ctx, `UPDATE call_sessions SET status=$2,ended_at=NOW() WHERE id=$1`, call.ID, status); err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, `UPDATE call_participants SET left_at=COALESCE(left_at,NOW()) WHERE call_id=$1`, call.ID); err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, `
		INSERT INTO call_revocations(reason,conversation_id,call_id,actor_user_id,target_user_id)
		VALUES('call_finished',$1,$2,$3,$3)
		ON CONFLICT DO NOTHING`, call.ConversationID, call.ID, call.CreatedBy); err != nil {
		return err
	}
	if err := tx.Commit(ctx); err != nil {
		return err
	}
	call.Status = status
	now := time.Now()
	call.EndedAt = &now
	return nil
}

func (s *server) afterCallFinished(ctx context.Context, call callSession) {
	users := s.callUserIDs(ctx, call.ID)
	s.publishCallEvent(ctx, users, "call.ended", call)
}

func (s *server) reapExpiredCalls(ctx context.Context) {
	ticker := time.NewTicker(5 * time.Second)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			s.expireRingingCalls(ctx)
		}
	}
}

func (s *server) expireRingingCalls(ctx context.Context) {
	cutoff := time.Now().Add(-ringTimeout)
	tx, err := s.db.Begin(ctx)
	if err != nil {
		log.Printf("expire ringing calls transaction failed: %v", err)
		return
	}
	defer tx.Rollback(ctx)
	rows, err := tx.Query(ctx, `
		UPDATE call_sessions
		SET status='cancelled',ended_at=NOW()
		WHERE status='ringing' AND created_at < $1
		RETURNING id,conversation_id,created_by,media_type,status,livekit_room,created_at,started_at,ended_at`, cutoff)
	if err != nil {
		log.Printf("expire ringing calls failed: %v", err)
		return
	}
	calls := []callSession{}
	for rows.Next() {
		var call callSession
		if err := rows.Scan(&call.ID, &call.ConversationID, &call.CreatedBy, &call.MediaType, &call.Status,
			&call.RoomName, &call.CreatedAt, &call.StartedAt, &call.EndedAt); err != nil {
			rows.Close()
			log.Printf("expire ringing calls scan failed: %v", err)
			return
		}
		calls = append(calls, call)
	}
	if err := rows.Err(); err != nil {
		rows.Close()
		log.Printf("expire ringing calls rows failed: %v", err)
		return
	}
	rows.Close()
	for _, call := range calls {
		if _, err := tx.Exec(ctx, `
			UPDATE call_participants SET left_at=COALESCE(left_at,NOW()) WHERE call_id=$1`, call.ID); err != nil {
			log.Printf("expire ringing participants failed call=%s: %v", call.ID, err)
			return
		}
		if _, err := tx.Exec(ctx, `
			INSERT INTO call_revocations(reason,conversation_id,call_id,actor_user_id,target_user_id)
			VALUES('call_finished',$1,$2,$3,$3)
			ON CONFLICT DO NOTHING`, call.ConversationID, call.ID, call.CreatedBy); err != nil {
			log.Printf("enqueue expired call cleanup failed call=%s: %v", call.ID, err)
			return
		}
	}
	if err := tx.Commit(ctx); err != nil {
		log.Printf("expire ringing calls commit failed: %v", err)
		return
	}
	for _, call := range calls {
		s.afterCallFinished(ctx, call)
	}
}

func (s *server) putPublicKey(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	if !s.allow(w, r, "call-key", claims.UserID, 120, time.Minute) {
		return
	}
	call, _, err := s.authorizedActiveCall(r.Context(), strings.TrimSpace(r.PathValue("id")), claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusForbidden, "not allowed to exchange call keys")
		return
	}
	var body struct {
		PublicKey publicJWK `json:"publicKey"`
	}
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4<<10))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&body) != nil || !validP256PublicJWK(body.PublicKey) {
		httpx.Error(w, http.StatusBadRequest, "invalid P-256 public key")
		return
	}
	record := publicKeyRecord{UserID: claims.UserID, PublicKey: body.PublicKey, UpdatedAt: time.Now().UTC()}
	raw, _ := json.Marshal(record)
	if err := s.redis.Set(r.Context(), publicKeyRedisKey(call.ID, claims.UserID), raw, cryptoRelayTTL).Err(); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "key relay unavailable")
		return
	}
	_ = s.redis.Del(r.Context(), envelopeRedisKey(call.ID, claims.UserID)).Err()
	s.publishRawEvent(r.Context(), []int64{call.CreatedBy}, callEvent{Type: "call.e2ee.key-request", ConversationID: call.ConversationID, CallID: call.ID})
	httpx.JSON(w, http.StatusOK, map[string]any{"ok": true, "expiresInSeconds": int(cryptoRelayTTL.Seconds())})
}

func (s *server) listPublicKeys(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	call, _, err := s.authorizedActiveCall(r.Context(), strings.TrimSpace(r.PathValue("id")), claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusForbidden, "not allowed to exchange call keys")
		return
	}
	items := []publicKeyRecord{}
	ids, err := s.joinedCallUserIDs(r.Context(), call.ID)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot check joined participants")
		return
	}
	for _, userID := range ids {
		raw, err := s.redis.Get(r.Context(), publicKeyRedisKey(call.ID, userID)).Bytes()
		if err != nil {
			continue
		}
		blocked, err := s.blockedPair(r.Context(), claims.UserID, userID)
		if err != nil {
			httpx.Error(w, http.StatusServiceUnavailable, "cannot verify call privacy")
			return
		}
		if blocked {
			continue
		}
		var record publicKeyRecord
		if json.Unmarshal(raw, &record) == nil && validP256PublicJWK(record.PublicKey) {
			items = append(items, record)
		}
	}
	httpx.JSON(w, http.StatusOK, items)
}

func (s *server) putEnvelope(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	if !s.allow(w, r, "call-envelope", claims.UserID, 300, time.Minute) {
		return
	}
	call, _, err := s.authorizedActiveCall(r.Context(), strings.TrimSpace(r.PathValue("id")), claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusForbidden, "not allowed to exchange call keys")
		return
	}
	if claims.UserID != call.CreatedBy {
		httpx.Error(w, http.StatusForbidden, "only the call creator can wrap encryption keys")
		return
	}
	var body struct {
		RecipientUserID int64  `json:"recipientUserId"`
		Generation      string `json:"generation"`
		IV              string `json:"iv"`
		Ciphertext      string `json:"ciphertext"`
	}
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 8<<10))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&body) != nil || body.RecipientUserID <= 0 || !validGeneration(body.Generation) || !validEnvelope(body.IV, body.Ciphertext) {
		httpx.Error(w, http.StatusBadRequest, "invalid encrypted key envelope")
		return
	}
	joined, err := s.joinedCallParticipant(r.Context(), call.ID, body.RecipientUserID)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot verify recipient membership")
		return
	}
	if !joined {
		httpx.Error(w, http.StatusForbidden, "recipient has not joined the call")
		return
	}
	blocked, err := s.blockedPair(r.Context(), claims.UserID, body.RecipientUserID)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot verify call privacy")
		return
	}
	if blocked {
		httpx.Error(w, http.StatusForbidden, "cannot exchange keys with blocked participant")
		return
	}
	envelope := keyEnvelope{
		SenderUserID: claims.UserID, RecipientUserID: body.RecipientUserID,
		Generation: body.Generation, IV: body.IV, Ciphertext: body.Ciphertext, UpdatedAt: time.Now().UTC(),
	}
	raw, _ := json.Marshal(envelope)
	if err := s.redis.Set(r.Context(), envelopeRedisKey(call.ID, body.RecipientUserID), raw, cryptoRelayTTL).Err(); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "key relay unavailable")
		return
	}
	s.publishRawEvent(r.Context(), []int64{body.RecipientUserID}, callEvent{Type: "call.e2ee.updated", ConversationID: call.ConversationID, CallID: call.ID})
	httpx.JSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (s *server) getEnvelope(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	call, _, err := s.authorizedActiveCall(r.Context(), strings.TrimSpace(r.PathValue("id")), claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusForbidden, "not allowed to exchange call keys")
		return
	}
	raw, err := s.redis.Get(r.Context(), envelopeRedisKey(call.ID, claims.UserID)).Bytes()
	if errors.Is(err, redis.Nil) {
		httpx.JSON(w, http.StatusOK, map[string]any{"envelope": nil})
		return
	}
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "key relay unavailable")
		return
	}
	var envelope keyEnvelope
	if json.Unmarshal(raw, &envelope) != nil || envelope.RecipientUserID != claims.UserID {
		httpx.Error(w, http.StatusServiceUnavailable, "invalid key relay state")
		return
	}
	blocked, err := s.blockedPair(r.Context(), claims.UserID, envelope.SenderUserID)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot verify call privacy")
		return
	}
	if blocked {
		httpx.Error(w, http.StatusForbidden, "cannot exchange keys with blocked participant")
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"envelope": envelope})
}

func (s *server) authorizedActiveCall(ctx context.Context, callID string, userID int64) (callSession, membership, error) {
	call, member, err := s.authorizedCall(ctx, callID, userID)
	if err != nil {
		return call, member, err
	}
	if call.Status != "ringing" && call.Status != "active" {
		return call, member, errors.New("call is inactive")
	}
	joined, err := s.joinedCallParticipant(ctx, call.ID, userID)
	if err != nil || !joined {
		return call, member, errors.New("participant has not joined or already left")
	}
	return call, member, nil
}

func (s *server) joinedCallParticipant(ctx context.Context, callID string, userID int64) (bool, error) {
	var joined bool
	err := s.db.QueryRow(ctx, `SELECT EXISTS (
		SELECT 1 FROM call_participants p
		JOIN call_sessions cs ON cs.id=p.call_id
		JOIN conversation_members cm ON cm.conversation_id=cs.conversation_id AND cm.user_id=p.user_id
		WHERE p.call_id=$1 AND p.user_id=$2 AND p.joined_at IS NOT NULL
		AND p.left_at IS NULL AND p.declined_at IS NULL
	)`, callID, userID).Scan(&joined)
	return joined, err
}

// Only joined participants may receive a wrapped E2EE media key.
func (s *server) joinedCallUserIDs(ctx context.Context, callID string) ([]int64, error) {
	rows, err := s.db.Query(ctx, `SELECT p.user_id FROM call_participants p
		JOIN call_sessions cs ON cs.id=p.call_id
		JOIN conversation_members cm ON cm.conversation_id=cs.conversation_id AND cm.user_id=p.user_id
		WHERE p.call_id=$1 AND p.joined_at IS NOT NULL AND p.left_at IS NULL
		AND p.declined_at IS NULL ORDER BY p.user_id`, callID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	ids := []int64{}
	for rows.Next() {
		var id int64
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		ids = append(ids, id)
	}
	return ids, rows.Err()
}

func (s *server) authorizedCall(ctx context.Context, callID string, userID int64) (callSession, membership, error) {
	if !validOpaqueID(callID, "call_") {
		return callSession{}, membership{}, pgx.ErrNoRows
	}
	call, err := s.loadCall(ctx, callID)
	if err != nil {
		return callSession{}, membership{}, err
	}
	member, err := s.membership(ctx, call.ConversationID, userID)
	if err != nil {
		return callSession{}, membership{}, err
	}
	return call, member, nil
}

func (s *server) loadCall(ctx context.Context, callID string) (callSession, error) {
	var call callSession
	err := s.db.QueryRow(ctx, `
		SELECT id,conversation_id,created_by,media_type,status,livekit_room,created_at,started_at,ended_at
		FROM call_sessions WHERE id=$1`, callID,
	).Scan(&call.ID, &call.ConversationID, &call.CreatedBy, &call.MediaType, &call.Status,
		&call.RoomName, &call.CreatedAt, &call.StartedAt, &call.EndedAt)
	return call, err
}

func (s *server) membership(ctx context.Context, conversationID, userID int64) (membership, error) {
	var member membership
	err := s.db.QueryRow(ctx, `
		SELECT c.type,cm.role FROM conversation_members cm
		JOIN conversations c ON c.id=cm.conversation_id
		WHERE cm.conversation_id=$1 AND cm.user_id=$2
          AND (c.type <> 'direct' OR NOT EXISTS(
            SELECT 1 FROM conversation_members other JOIN user_blocks b ON
              (b.blocker_id=$2 AND b.blocked_id=other.user_id) OR
              (b.blocked_id=$2 AND b.blocker_id=other.user_id)
            WHERE other.conversation_id=c.id AND other.user_id<>$2))`, conversationID, userID,
	).Scan(&member.ConversationType, &member.Role)
	return member, err
}

func (s *server) conversationMembers(ctx context.Context, conversationID int64) ([]participant, error) {
	rows, err := s.db.Query(ctx, `SELECT user_id,role,joined_at FROM conversation_members WHERE conversation_id=$1 ORDER BY user_id`, conversationID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	items := []participant{}
	for rows.Next() {
		var item participant
		var joined time.Time
		if err := rows.Scan(&item.UserID, &item.Role, &joined); err != nil {
			return nil, err
		}
		items = append(items, item)
	}
	return items, rows.Err()
}

func (s *server) callParticipantRole(ctx context.Context, callID string, userID int64) (string, bool, error) {
	var role string
	var declinedAt *time.Time
	err := s.db.QueryRow(ctx, `SELECT role,declined_at FROM call_participants WHERE call_id=$1 AND user_id=$2`, callID, userID).Scan(&role, &declinedAt)
	return role, declinedAt != nil, err
}

func (s *server) callUserIDs(ctx context.Context, callID string) []int64 {
	rows, err := s.db.Query(ctx, `SELECT user_id FROM call_participants WHERE call_id=$1 ORDER BY user_id`, callID)
	if err != nil {
		return nil
	}
	defer rows.Close()
	ids := []int64{}
	for rows.Next() {
		var id int64
		if rows.Scan(&id) == nil {
			ids = append(ids, id)
		}
	}
	return ids
}

func (s *server) allow(w http.ResponseWriter, r *http.Request, scope string, userID int64, limit int64, window time.Duration) bool {
	allowed, _, err := s.limiter.Allow(r.Context(), scope, fmt.Sprintf("u:%d", userID), limit, window)
	if err != nil {
		log.Printf("call rate limiter failed scope=%s user=%d: %v", scope, userID, err)
		httpx.Error(w, http.StatusServiceUnavailable, "call service temporarily unavailable")
		return false
	}
	if !allowed {
		w.Header().Set("Retry-After", fmt.Sprintf("%d", int(window.Seconds())))
		httpx.Error(w, http.StatusTooManyRequests, "too many call requests")
		return false
	}
	return true
}

func (s *server) publishCallEvent(ctx context.Context, userIDs []int64, eventType string, call callSession) {
	copy := call
	s.publishRawEvent(ctx, userIDs, callEvent{Type: eventType, ConversationID: call.ConversationID, CallID: call.ID, Call: &copy})
}

func (s *server) publishRawEvent(ctx context.Context, userIDs []int64, event callEvent) {
	raw, _ := json.Marshal(event)
	for _, id := range userIDs {
		_ = s.redis.Publish(ctx, fmt.Sprintf("chatnet:user:%d", id), raw).Err()
	}
}

func (s *server) sendPushAsync(userIDs []int64, notification onesignalx.Notification) {
	if !s.push.Configured() || len(userIDs) == 0 {
		return
	}
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
		defer cancel()
		if err := s.push.SendForUsers(ctx, s.db, userIDs, onesignalx.Calls, notification); err != nil {
			log.Printf("call push notification failed: %T", err)
		}
	}()
}

func (s *server) liveKitConfigured() bool {
	return strings.HasPrefix(s.liveKitURL, "wss://") && s.liveKitAPIKey != "" && len(s.liveKitAPISecret) >= 16
}

func (s *server) liveKitJoinToken(roomName, identity string) (string, error) {
	if !s.liveKitConfigured() {
		return "", errors.New("livekit is not configured")
	}
	canPublish, canSubscribe, canPublishData := true, true, true
	grant := &auth.VideoGrant{RoomJoin: true, Room: roomName, CanPublish: &canPublish, CanSubscribe: &canSubscribe, CanPublishData: &canPublishData}
	return auth.NewAccessToken(s.liveKitAPIKey, s.liveKitAPISecret).
		SetVideoGrant(grant).SetRoomConfig(&lk.RoomConfiguration{Name: roomName, MaxParticipants: maxCallParticipants}).
		SetIdentity(identity).SetValidFor(liveKitTokenTTL).ToJWT()
}

func (s *server) liveKitParticipantRemovalToken(roomName string) (string, error) {
	return auth.NewAccessToken(s.liveKitAPIKey, s.liveKitAPISecret).
		SetVideoGrant(&auth.VideoGrant{RoomAdmin: true, Room: roomName}).
		SetValidFor(time.Minute).ToJWT()
}

func (s *server) removeLiveKitParticipant(ctx context.Context, roomName string, userID int64) error {
	return s.removeLiveKitParticipantAt(ctx, roomName, userID)
}

func (s *server) removeLiveKitParticipantAt(ctx context.Context, roomName string, userID int64) error {
	if !s.liveKitConfigured() || roomName == "" {
		return nil
	}
	token, err := s.liveKitParticipantRemovalToken(roomName)
	if err != nil {
		return err
	}
	baseURL := "https://" + strings.TrimPrefix(s.liveKitURL, "wss://")
	client := &http.Client{Timeout: 5 * time.Second, Transport: bearerTransport{base: http.DefaultTransport, token: token}}
	service := lk.NewRoomServiceProtobufClient(baseURL, client)
	return removeLiveKitParticipantAndRevoke(ctx, service, roomName, userID)
}

func (s *server) deleteLiveKitRoom(ctx context.Context, roomName string) error {
	if !s.liveKitConfigured() || roomName == "" {
		return nil
	}
	token, err := auth.NewAccessToken(s.liveKitAPIKey, s.liveKitAPISecret).
		SetVideoGrant(&auth.VideoGrant{RoomCreate: true, RoomList: true}).SetValidFor(time.Minute).ToJWT()
	if err != nil {
		return err
	}
	baseURL := "https://" + strings.TrimPrefix(s.liveKitURL, "wss://")
	client := &http.Client{Timeout: 5 * time.Second, Transport: bearerTransport{base: http.DefaultTransport, token: token}}
	service := lk.NewRoomServiceProtobufClient(baseURL, client)
	rooms, err := service.ListRooms(ctx, &lk.ListRoomsRequest{Names: []string{roomName}})
	if err != nil {
		return err
	}
	if rooms == nil {
		return errors.New("livekit returned no room list")
	}
	for _, room := range rooms.Rooms {
		if room.Name == roomName {
			_, err = service.DeleteRoom(ctx, &lk.DeleteRoomRequest{Room: roomName})
			return err
		}
	}
	return nil
}

func (s *server) cleanupCallCrypto(ctx context.Context, callID string, userIDs []int64) error {
	keys := make([]string, 0, len(userIDs)*2)
	for _, id := range userIDs {
		keys = append(keys, publicKeyRedisKey(callID, id), envelopeRedisKey(callID, id))
	}
	if len(keys) > 0 {
		if s.redis == nil {
			return errors.New("redis is not configured")
		}
		if err := s.redis.Del(ctx, keys...).Err(); err != nil {
			log.Printf("call crypto cleanup failed call=%s code=%s", callID, safeCallErrorCode(err))
			return err
		}
	}
	return nil
}

func participantIdentity(userID int64) string { return fmt.Sprintf("u_%d", userID) }
func publicKeyRedisKey(callID string, userID int64) string {
	return fmt.Sprintf("chatnet:call:%s:e2ee:pub:%d", callID, userID)
}
func envelopeRedisKey(callID string, userID int64) string {
	return fmt.Sprintf("chatnet:call:%s:e2ee:env:%d", callID, userID)
}

func validP256PublicJWK(key publicJWK) bool {
	if key.Kty != "EC" || key.Crv != "P-256" || len(key.X) < 40 || len(key.X) > 64 || len(key.Y) < 40 || len(key.Y) > 64 {
		return false
	}
	x, errX := base64.RawURLEncoding.DecodeString(key.X)
	y, errY := base64.RawURLEncoding.DecodeString(key.Y)
	return errX == nil && errY == nil && len(x) == 32 && len(y) == 32
}

func validEnvelope(iv, ciphertext string) bool {
	ivRaw, errIV := base64.RawURLEncoding.DecodeString(iv)
	cipherRaw, errCipher := base64.RawURLEncoding.DecodeString(ciphertext)
	return errIV == nil && errCipher == nil && len(ivRaw) == 12 && len(cipherRaw) >= 16 && len(cipherRaw) <= 2048
}

func validGeneration(value string) bool {
	if len(value) < 8 || len(value) > 80 {
		return false
	}
	for _, r := range value {
		if !(r >= 'a' && r <= 'z' || r >= 'A' && r <= 'Z' || r >= '0' && r <= '9' || r == '-' || r == '_') {
			return false
		}
	}
	return true
}

func secureID(prefix string, size int) (string, error) {
	if size < 16 {
		return "", errors.New("secure id requires at least 128 bits")
	}
	buf := make([]byte, size)
	if _, err := rand.Read(buf); err != nil {
		return "", err
	}
	return prefix + hex.EncodeToString(buf), nil
}

func validOpaqueID(value, prefix string) bool {
	if !strings.HasPrefix(value, prefix) {
		return false
	}
	raw := strings.TrimPrefix(value, prefix)
	if len(raw) != 32 {
		return false
	}
	_, err := hex.DecodeString(raw)
	return err == nil
}
