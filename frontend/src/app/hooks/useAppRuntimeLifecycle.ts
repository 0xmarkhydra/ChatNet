import type { Notice } from "../../shared/types/api";
import { sourceCopyBundle } from "../../shared/i18n/locale";
import { useSessionKeepalive } from "./useSessionKeepalive";
import { useAppRealtime } from "./useAppRealtime";
import { useUnreadDocumentTitle } from "./useUnreadDocumentTitle";
import { useFeedRefreshInterval } from "./useFeedRefreshInterval";
import { useDesktopNotifications } from "../../features/chat/hooks/useDesktopNotifications";
import { useIncomingMessageAutoTranslation } from "../../features/chat/hooks/useIncomingMessageAutoTranslation";
import { restoreConversationFromNotification } from "../../features/chat/lib/conversationMembershipLifecycle";
import { feedPostIdFromPath } from "../router/routes";
import type { Tab } from "../../shared/types/navigation";
import type { useChatInboxRuntime } from "../../features/chat/hooks/useChatInboxRuntime";
import type { RefObject } from "react";

type Realtime = Parameters<typeof useAppRealtime>[0];
type Notification = Parameters<typeof useDesktopNotifications>[0];
type AutoTranslation = Parameters<typeof useIncomingMessageAutoTranslation>[0];

type Options = Pick<Realtime, "session" | "sessionRef" | "apiFetch" | "setStatus" | "responseCache" | "purgeConversation" | "tabRef"> & {
  sessionClient: Parameters<typeof useSessionKeepalive>[2];
  inbox: Pick<ReturnType<typeof useChatInboxRuntime>, "conversationCategories" | "refreshConversations" | "reconcileConversationMemberships" | "revokedConversationIds" | "membershipSnapshot" | "membershipEventSequence" | "membershipSyncSequence" | "setConversations">;
  feed: Pick<Realtime, "refreshPosts" | "refreshStories">;
  contacts: Pick<Realtime, "refreshFriendConnections">;
  panel: Pick<Realtime, "activeConversationIdRef" | "activeChannelIdRef"> & Pick<Notification, "activeConversationId">;
  activeConversationTypeRef: Realtime["activeConversationTypeRef"];
  room: Pick<Realtime, "refreshGroupMembers" | "refreshPinnedMessages" | "clearPinnedMessages" | "setMessages"> & Pick<AutoTranslation, "messages">;
  runtime: Pick<Realtime, "messageChanges" | "pendingSend" | "messageReceipts" | "setOutgoingMessage">;
  drafts: Pick<Realtime, "setMessageDrafts">;
  outbox: { confirmOutgoingMessage: Realtime["onMessageConfirmed"] };
  translation: Pick<Realtime, "setTranslations"> & Pick<AutoTranslation, "translations"> & { effectiveAutoTranslate: boolean; effectiveTargetLanguage: string; translationAttempted: AutoTranslation["attempted"] };
  translationPreferencesLoaded: boolean;
  translateMessage: AutoTranslation["translateMessage"];
  sound: Pick<Realtime, "messageSound" | "messageSoundEnabledRef"> & { messageSoundEnabled: boolean };
  tab: Tab;
  pathname: string;
  feedViewRef: RefObject<HTMLDivElement | null>;
  switchTab: (tab: Tab) => void;
  selectConversation: (id: number) => void;
  logout: (revoke?: boolean, clearStorage?: boolean) => void;
  setNotice: Notice;
};

/** Keep connection, native notification, feed refresh and incoming translation lifetimes
 * in their original order. Feature controllers still own their data and subscriptions. */
export function useAppRuntimeLifecycle(o: Options) {
  const { session, sessionRef, apiFetch, setStatus, sessionClient, inbox, panel, room, runtime, translation, sound } = o;
  const { conversationCategories: categories } = inbox;
  const sessionId = session?.sessionId ?? null;
  useSessionKeepalive(sessionId, sessionRef, sessionClient, setStatus);

  const nativeNotifications = useDesktopNotifications({
    session, sessionRef, apiFetch, checkSession: sessionClient.check,
    activeConversationId: panel.activeConversationId, tab: o.tab, sound: sound.messageSoundEnabled,
    onError: message => o.setNotice(message, "warning"),
    onOpen: conversation => restoreConversationFromNotification(conversation, {
      revokedConversationIds: inbox.revokedConversationIds,
      membershipSnapshot: inbox.membershipSnapshot,
      setConversations: inbox.setConversations,
      switchTab: o.switchTab,
      selectConversation: o.selectConversation,
    }),
  });
  useUnreadDocumentTitle(nativeNotifications.unreadCount);

  useAppRealtime({
    onCategoryAssignmentChanged: categories.applyAssignment,
    onCategoriesChanged: () => { void categories.refreshCategories(); categories.refreshFiltered(); },
    refreshCategoryConversations: categories.refreshFiltered,
    responseCache: o.responseCache, checkSession: sessionClient.check,
    expireSession: () => {
      o.logout(false);
      o.setNotice(sourceCopyBundle["copy.notifications.system.sessionRevoked"], "warning");
    },
    session, sessionRef, apiFetch, setStatus,
    refreshConversations: inbox.refreshConversations, reconcileConversationMemberships: inbox.reconcileConversationMemberships,
    revokedConversationIds: inbox.revokedConversationIds, membershipSnapshot: inbox.membershipSnapshot,
    membershipEventSequence: inbox.membershipEventSequence, membershipSyncSequence: inbox.membershipSyncSequence,
    setConversations: inbox.setConversations,
    refreshPosts: o.feed.refreshPosts, refreshStories: o.feed.refreshStories, refreshFriendConnections: o.contacts.refreshFriendConnections,
    purgeConversation: o.purgeConversation,
    activeConversationIdRef: panel.activeConversationIdRef, activeChannelIdRef: panel.activeChannelIdRef,
    activeConversationTypeRef: o.activeConversationTypeRef,
    refreshGroupMembers: room.refreshGroupMembers, refreshPinnedMessages: room.refreshPinnedMessages,
    clearPinnedMessages: room.clearPinnedMessages, setMessages: room.setMessages,
    messageChanges: runtime.messageChanges, setTranslations: translation.setTranslations,
    messageSound: sound.messageSound, messageSoundEnabledRef: sound.messageSoundEnabledRef, tabRef: o.tabRef,
    pendingSend: runtime.pendingSend, setMessageDrafts: o.drafts.setMessageDrafts,
    messageReceipts: runtime.messageReceipts, setOutgoingMessage: runtime.setOutgoingMessage,
    onMessageConfirmed: o.outbox.confirmOutgoingMessage,
  });

  useFeedRefreshInterval({
    enabled: o.tab === "feed" && Boolean(session?.token), sessionId, sessionToken: session?.token ?? null,
    refreshPosts: () => o.feed.refreshPosts({ preserveOrder: feedPostIdFromPath(o.pathname) !== null || !o.feedViewRef.current || o.feedViewRef.current.scrollTop > 0 }),
    refreshStories: o.feed.refreshStories,
  });

  useIncomingMessageAutoTranslation({
    enabled: translation.effectiveAutoTranslate, preferencesLoaded: o.translationPreferencesLoaded,
    messages: room.messages, targetLanguage: translation.effectiveTargetLanguage,
    userId: session?.user.id ?? null, sessionId, activeConversationId: panel.activeConversationId,
    translations: translation.translations, attempted: translation.translationAttempted, translateMessage: o.translateMessage,
  });

  return nativeNotifications;
}
