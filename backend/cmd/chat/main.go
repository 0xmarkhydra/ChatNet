package main

import (
	"context"
	"fmt"
	"log"
	"net/http"
	"strconv"

	"chatnet/internal/authx"
	"chatnet/internal/config"
	"chatnet/internal/database"
	"chatnet/internal/httpx"
	"chatnet/internal/objectstore"
	"chatnet/internal/onesignalx"
	"chatnet/internal/redisx"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

type server struct {
	db           *pgxpool.Pool
	redis        *redis.Client
	streamReader *redis.Client
	sseResync    sseResyncCounters
	outboxDrain  outboxDrainCounters
	jwtSecret    string
	push         *onesignalx.Client
	storage      *objectstore.Client
	// Tests can exercise the disabled state; production enables with verified forwarding.
	messageExpiryEnabled bool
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
		return fmt.Errorf("chat schema migration: %w", err)
	}
	if err := database.MigrateScheduledMessages(ctx, db); err != nil {
		return fmt.Errorf("chat scheduled messages migration: %w", err)
	}

	rdb, err := redisx.Open(ctx)
	if err != nil {
		return err
	}
	defer rdb.Close()
	streamReader, err := redisx.NewClientFromEnv()
	if err != nil {
		return err
	}
	defer streamReader.Close()

	s := &server{
		db:                   db,
		redis:                rdb,
		streamReader:         streamReader,
		jwtSecret:            config.Env("JWT_SECRET", "dev-secret-change-me"),
		push:                 onesignalx.New(config.Env("ONESIGNAL_APP_ID", ""), config.Env("ONESIGNAL_REST_API_KEY", "")),
		storage:              objectstore.NewFromEnv(),
		messageExpiryEnabled: true,
	}
	if _, err := authx.InstallJWTRotationFromEnv(config.Env, s.jwtSecret, log.Printf); err != nil {
		return fmt.Errorf("jwt rotation: %w", err)
	}
	port := config.Env("PORT", "8082")
	log.Printf("chat service listening on :%s", port)
	return httpx.RunServer(&http.Server{Addr: ":" + port, Handler: s.routes()}, s.expireNearby, s.cleanupOrphanChatMedia, s.runScheduledMessages, s.runMessageExpiry, s.runGroupReminders, s.runLiveLocations, s.runTrustedLocations, s.runRealtimeOutbox, s.sseResync.run, s.outboxDrain.run, database.ObservePool("chat", db), redisx.ObservePool("chat", "regular", rdb), redisx.ObservePool("chat", "stream", streamReader))
}

// routes maps every endpoint; session-protected ones validate the cached
// session before the handler runs.
func (s *server) routes() *http.ServeMux {
	mux := http.NewServeMux()
	session := func(h http.HandlerFunc) http.Handler {
		return authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h)
	}
	unlocked := func(h http.HandlerFunc) http.Handler { return session(s.requireUnlockedConversation(h)) }
	s.registerScheduledMessages(mux)
	s.registerChatLock(mux)
	s.registerSavedPlaces(mux)
	s.registerTyping(mux)
	s.registerLocations(mux)
	s.registerContactCards(mux)
	s.registerTripCards(mux)
	mux.HandleFunc("GET /ready", httpx.Ready(s.db, s.redis))
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, _ *http.Request) {
		httpx.JSON(w, http.StatusOK, map[string]string{"status": "ok", "service": "chat"})
	})
	mux.Handle("GET /api/push/config", session(s.pushConfig))
	mux.Handle("POST /api/push/subscription", session(s.upsertPushSubscription))
	mux.Handle("DELETE /api/push/subscription", session(s.deletePushSubscription))
	mux.Handle("POST /api/push/test", session(s.testPushNotification))
	mux.Handle("POST /api/media/presign", session(s.presignMedia))
	mux.Handle("POST /api/media/discard", session(s.discardMedia))
	mux.Handle("PUT /api/media/relay", session(s.relayMediaUpload))
	mux.HandleFunc("GET /api/media/chat/{id}", s.serveChatMedia)
	mux.Handle("GET /api/users/{username}/profile", session(s.getUserProfile))
	mux.Handle("GET /api/profile/note", session(s.getProfileNote))
	mux.Handle("POST /api/profile/note", session(s.saveProfileNote))
	mux.Handle("DELETE /api/profile/note", session(s.deleteProfileNote))
	mux.Handle("GET /api/users/{username}/note", session(s.getProfileNote))
	mux.Handle("GET /api/profile", session(s.getProfile))
	mux.Handle("PUT /api/profile", session(s.updateProfile))
	mux.Handle("PUT /api/profile/media", session(s.updateProfileMedia))
	mux.HandleFunc("GET /api/users/{username}/avatar", func(w http.ResponseWriter, r *http.Request) { s.profileAsset(w, r, "avatar") })
	mux.HandleFunc("GET /api/users/{username}/cover", func(w http.ResponseWriter, r *http.Request) { s.profileAsset(w, r, "cover") })
	mux.Handle("GET /api/users/search", session(s.searchUsers))
	mux.Handle("GET /api/users/suggestions", session(s.suggestUsers))
	mux.Handle("POST /api/users/nearby", session(s.findNearby))
	mux.Handle("DELETE /api/users/nearby", session(s.stopNearby))
	mux.Handle("GET /api/friends", session(s.listFriends))
	mux.Handle("GET /api/v1/entities/friends", session(s.listFriends))
	mux.Handle("GET /api/contacts/{id}/common-groups", session(s.listCommonGroups))
	mux.Handle("POST /api/chat/stickers/create", session(s.createAISticker))
	mux.Handle("GET /api/chat/quick-replies", session(s.listQuickReplies))
	mux.Handle("PUT /api/chat/quick-replies/{key}", session(s.mutateQuickReply))
	mux.Handle("DELETE /api/chat/quick-replies/{key}", session(s.mutateQuickReply))
	mux.Handle("GET /api/contacts", session(s.listContactMetadata))
	mux.Handle("PUT /api/contacts/{id}", session(s.updateContactMetadata))
	mux.Handle("GET /api/friends/requests", session(s.listFriendRequests))
	mux.Handle("GET /api/v1/entities/friends/requests", session(s.listFriendRequests))
	mux.Handle("POST /api/friends/{id}", session(s.sendFriendRequest))
	mux.Handle("POST /api/friends/{id}/accept", session(s.acceptFriendRequest))
	mux.Handle("DELETE /api/friends/{id}", session(s.removeFriendConnection))
	mux.Handle("GET /api/privacy", session(s.getPrivacy))
	mux.Handle("PUT /api/privacy", session(s.updatePrivacy))
	s.registerUserFollows(mux)
	s.registerTrustedContacts(mux)
	s.registerTrustedLocations(mux)
	s.registerSafetyAlerts(mux)
	mux.Handle("GET /api/users/blocked", session(s.listBlockedUsers))
	mux.Handle("POST /api/users/{id}/block", session(s.blockUser))
	mux.Handle("DELETE /api/users/{id}/block", session(s.unblockUser))
	mux.Handle("POST /api/users/{id}/report", session(s.reportUser))
	mux.Handle("GET /api/preferences", session(s.getPreferences))
	mux.Handle("GET /api/preferences/notifications", session(s.getNotificationPreferences))
	mux.Handle("PUT /api/preferences/notifications", session(s.putNotificationPreferences))
	mux.Handle("PUT /api/preferences", session(s.updatePreferences))
	mux.Handle("GET /api/preferences/translation", session(s.getTranslationPreferences))
	mux.Handle("PUT /api/preferences/translation", session(s.updateTranslationPreferences))
	mux.Handle("GET /api/conversation-categories", session(s.listCategories))
	mux.Handle("POST /api/conversation-categories", session(s.saveCategory))
	mux.Handle("PUT /api/conversation-categories/{categoryId}", session(s.saveCategory))
	mux.Handle("DELETE /api/conversation-categories/{categoryId}", session(s.deleteCategory))
	mux.Handle("PUT /api/conversations/{id}/category", session(s.assignCategory))
	mux.Handle("GET /api/link-preview", session(s.getLinkPreview))
	s.registerSavedMessages(mux)
	s.registerStickers(mux)
	mux.Handle("GET /api/conversations", session(s.listConversations))
	mux.Handle("PUT /api/conversations/{id}/archive", session(s.setConversationArchive))
	mux.Handle("DELETE /api/conversations/{id}/archive", session(s.setConversationArchive))
	mux.Handle("PUT /api/conversations/{id}/pin", session(s.setConversationPin))
	mux.Handle("DELETE /api/conversations/{id}/pin", session(s.setConversationPin))
	mux.Handle("GET /api/conversations/{id}/pins", session(s.listPinnedMessages))
	mux.Handle("GET /api/chat/search", session(s.quickChatSearch))
	mux.Handle("GET /api/conversations/unread", session(s.unreadSummary))
	mux.Handle("GET /api/conversations/memberships", session(s.listConversationMemberships))
	mux.Handle("POST /api/conversations/direct", session(s.createDirect))
	mux.Handle("POST /api/conversations/groups", session(s.createGroup))
	mux.Handle("GET /api/groups/joined", session(s.listJoinedCommunities))
	mux.Handle("GET /api/groups/public", session(s.listPublicCommunities))
	mux.Handle("POST /api/groups/{id}/join", session(s.joinPublicCommunity))
	mux.Handle("GET /api/conversations/{id}/community", session(s.getCommunityProfile))
	mux.Handle("PATCH /api/conversations/{id}/community", session(s.patchCommunityProfile))
	mux.Handle("GET /api/conversations/{id}/translation-settings", session(s.conversationTranslationSettings))
	mux.Handle("PUT /api/conversations/{id}/translation-settings", session(s.conversationTranslationSettings))
	mux.Handle("GET /api/conversations/{id}/notification-settings", session(s.getGroupNotificationPreferences))
	mux.Handle("PUT /api/conversations/{id}/notification-settings", session(s.putGroupNotificationPreferences))
	mux.Handle("GET /api/conversations/{id}/avatar", session(s.groupAvatarCapability))
	mux.Handle("PUT /api/conversations/{id}/avatar", session(s.updateGroupAvatar))
	mux.Handle("GET /api/conversations/{id}/channels", session(s.listGroupChannels))
	mux.Handle("POST /api/conversations/{id}/channel-read", session(s.markGroupChannelRead))
	mux.Handle("POST /api/conversations/{id}/channels", session(s.createGroupChannel))
	mux.Handle("PATCH /api/conversations/{id}/channels/{channelId}", session(s.updateGroupChannel))
	mux.Handle("DELETE /api/conversations/{id}/channels/{channelId}", session(s.deleteGroupChannel))
	mux.Handle("GET /api/conversations/{id}/channels/{channelId}/members", session(s.listPrivateChannelMembers))
	mux.Handle("PUT /api/conversations/{id}/channels/{channelId}/members/{userId}", session(s.changePrivateChannelMember))
	mux.Handle("DELETE /api/conversations/{id}/channels/{channelId}/members/{userId}", session(s.changePrivateChannelMember))
	mux.Handle("GET /api/conversations/{id}/channels/{channelId}/notifications", session(s.getChannelNotifications))
	mux.Handle("PUT /api/conversations/{id}/channels/{channelId}/notifications", session(s.putChannelNotifications))
	mux.Handle("GET /api/conversations/{id}/channels/{channelId}/avatar", session(s.channelAvatarCapability))
	mux.Handle("PUT /api/conversations/{id}/channels/{channelId}/avatar", session(s.updateChannelAvatar))
	mux.Handle("GET /api/conversations/{id}/activities", session(s.listGroupActivities))
	mux.Handle("POST /api/conversations/{id}/activities", unlocked(s.createGroupActivity))
	mux.Handle("DELETE /api/conversations/{id}/activities/{activityId}", unlocked(s.cancelGroupReminder))
	mux.Handle("POST /api/conversations/{id}/activities/{activityId}/close", unlocked(s.changeGroupPoll))
	mux.Handle("POST /api/conversations/{id}/activities/{activityId}/options", unlocked(s.changeGroupPoll))
	mux.Handle("POST /api/conversations/{id}/activities/{activityId}/vote", unlocked(s.voteGroupActivity))
	mux.Handle("PUT /api/conversations/{id}/activities/{activityId}/pin", unlocked(s.setGroupActivityPin))
	mux.Handle("DELETE /api/conversations/{id}/activities/{activityId}/pin", unlocked(s.setGroupActivityPin))
	mux.Handle("GET /api/conversations/{id}/e2ee/status", session(s.getMLSConversationStatus))
	mux.Handle("GET /api/conversations/{id}/e2ee/events", session(s.listMLSEvents))
	mux.Handle("GET /api/conversations/{id}/e2ee/consents", session(s.getMLSPilotConsents))
	mux.Handle("POST /api/conversations/{id}/e2ee/consents", session(s.approveMLSPilot))
	mux.Handle("POST /api/conversations/{id}/e2ee/bootstrap", session(s.bootstrapMLSConversation))
	mux.Handle("POST /api/conversations/{id}/e2ee/events", session(s.publishMLSEvent))
	mux.Handle("GET /api/conversations/{id}/messages", session(s.listMessages))
	mux.Handle("DELETE /api/conversations/{id}/history", unlocked(s.clearConversationHistory))
	mux.Handle("GET /api/conversations/{id}/shared", session(s.listSharedContent))
	mux.Handle("GET /api/conversations/{id}/shared/stats", session(s.sharedContentStats))
	mux.Handle("POST /api/conversations/{id}/messages", session(s.createMessage))
	mux.Handle("PATCH /api/messages/{id}", session(s.editMessage))
	mux.Handle("DELETE /api/messages/{id}", session(s.deleteMessage))
	mux.Handle("POST /api/conversations/{id}/report", session(s.reportGroup))
	mux.Handle("POST /api/messages/{id}/report", session(s.reportMessage))
	mux.Handle("POST /api/messages/{id}/reactions", session(s.toggleMessageReaction))
	mux.Handle("GET /api/messages/{id}/reactions", session(s.listMessageReactionUsers))
	mux.Handle("PUT /api/messages/{id}/pin", session(s.setMessagePin))
	mux.Handle("DELETE /api/messages/{id}/pin", session(s.setMessagePin))
	mux.Handle("PUT /api/conversations/{id}/wallpaper", session(s.setChatWallpaper))
	mux.Handle("PUT /api/conversations/{id}/read-state", session(s.setConversationReadState))
	mux.Handle("POST /api/conversations/{id}/read", session(s.markRead))
	mux.Handle("PATCH /api/conversations/{id}", session(s.updateGroup))
	mux.Handle("GET /api/conversations/{id}/members", unlocked(s.listGroupMembers))
	mux.Handle("POST /api/conversations/{id}/members", session(s.addGroupMembers))
	mux.Handle("PATCH /api/conversations/{id}/members/{userId}", session(s.updateGroupMemberRole))
	mux.Handle("PUT /api/conversations/{id}/members/{userId}/nickname", session(s.setGroupNickname))
	mux.Handle("DELETE /api/conversations/{id}/members/{userId}", session(s.removeGroupMember))
	mux.Handle("GET /api/conversations/{id}/group-settings", unlocked(s.getGroupSettings))
	mux.Handle("PATCH /api/conversations/{id}/group-settings", unlocked(s.patchGroupSettings))
	mux.Handle("POST /api/conversations/{id}/invites", session(s.createGroupInvite))
	mux.Handle("GET /api/conversations/{id}/invites", session(s.listGroupInvites))
	mux.Handle("DELETE /api/conversations/{id}/invites/{inviteId}", session(s.revokeGroupInvite))
	mux.Handle("GET /api/group-invites/{token}", session(s.previewGroupInvite))
	mux.Handle("POST /api/group-invites/{token}/join", session(s.joinGroupInvite))
	mux.Handle("POST /api/group-invites/event/{id}/join", session(s.joinEventGroup))
	mux.Handle("GET /api/conversations/{id}/join-requests", session(s.listGroupJoinRequests))
	mux.Handle("POST /api/conversations/{id}/join-requests/{requestId}", session(s.reviewGroupJoinRequest))
	mux.Handle("GET /api/conversations/{id}/admin-audit", unlocked(s.listGroupAudit))
	mux.Handle("GET /api/events", session(s.events))
	mux.Handle("POST /api/v1/entities/users/batch", session(func(w http.ResponseWriter, r *http.Request) {
		httpx.RequestID(http.HandlerFunc(s.batchEntityUsers)).ServeHTTP(w, r)
	}))
	mux.Handle("GET /api/v1/entities/contacts", session(func(w http.ResponseWriter, r *http.Request) {
		httpx.RequestID(http.HandlerFunc(s.listEntityContacts)).ServeHTTP(w, r)
	}))
	return mux
}

func (s *server) isMember(ctx context.Context, conversationID, userID int64) bool {
	exists, err := s.memberExists(ctx, conversationID, userID)
	return err == nil && exists
}

func (s *server) memberExists(ctx context.Context, conversationID, userID int64) (bool, error) {
	var exists bool
	err := s.db.QueryRow(ctx, `
		SELECT EXISTS(
			SELECT 1 FROM conversation_members WHERE conversation_id=$1 AND user_id=$2
		)`, conversationID, userID).Scan(&exists)
	return exists, err
}

func (s *server) memberIDs(ctx context.Context, conversationID int64) []int64 {
	rows, err := s.db.Query(ctx, `SELECT user_id FROM conversation_members WHERE conversation_id=$1`, conversationID)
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

func parseID(w http.ResponseWriter, raw string) (int64, bool) {
	id, err := strconv.ParseInt(raw, 10, 64)
	if err != nil || id <= 0 {
		httpx.Error(w, http.StatusBadRequest, "invalid id")
		return 0, false
	}
	return id, true
}
