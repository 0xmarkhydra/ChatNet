import type { ChatSectionProps } from "./ChatSectionProps";
import { pickViewProps } from "../../../shared/utils/pickViewProps";

// Only view-facing fields cross the controller boundary. Internal refs,
// mutation locks, and cache setters not used by ChatSection stay with owners.
const fields = {
  panel: [
    "activeConversationId", "activeConversationIdRef", "selectedChannelId", "groupChannels",
    "conversationDetailsOpen", "groupChannelBusy", "groupMemberViewOpen", "historyActionBusy",
    "messageSearchOpen", "replyingTo", "setConversationActionId", "setConversationDetailsOpen",
    "setConversationMenuPosition", "setGroupActivityCreateKind", "setGroupActivityViewedId",
    "setGroupMemberViewOpen", "setMessageActionId", "setMessageActionMode", "setMessageSearchOpen",
    "setReplyingTo", "setSharedContentOpen", "sharedContentOpen",
  ],
  runtime: [
    "messagesScrollRef", "setMessageScrollAtBottom", "setMessageCopyTarget", "messageSending",
    "outgoingMessage", "reactionPreviews", "bottomRef",
  ],
  drafts: [
    "messageText", "messageAttachments", "setMessageText",
  ],
  outbox: [
    "chatOutbox", "chatOnline", "updateChatOutbox",
  ],
  inbox: [
    "setConversations", "hasMoreConversations", "conversationLoadingMore", "conversationListError",
    "refreshConversations", "loadMoreConversations", "conversationCategories",
  ],
  room: [
    "hasMoreMessages", "messagesLoadingMore", "messageHistoryLoading", "unreadMessageId",
    "messageHistoryError", "retryMessageHistory", "messageGapBefore", "messageGapLoading",
    "loadMissingMessages", "loadOlderMessages", "groupSettingsOpen", "setGroupSettingsOpen", "groupMembers",
    "groupInviteSearch", "setGroupInviteSearch", "groupInviteSelection", "setGroupInviteSelection",
    "groupBusy", "activeGroupMember", "canManageActiveGroup", "canInviteActiveGroup", "canEditGroup",
    "groupInviteCandidates", "openGroupSettings", "refreshGroupMembers", "inviteGroupMembers",
    "changeGroupMemberRole", "removeGroupMember", "pinBusy", "toggleMessagePin", "prefetchConversation",
    "conversationListSearch",
  ],
  mutations: [
    "canSend", "canSendLike", "retryQueuedChatMessages", "sendMessage", "sendLike", "toggleReaction",
  ],
  presentation: [
    "conversationBlocked", "pinnedItems", "sortedGroupActivityEvents", "chatFriend", "visibleMessages",
  ],
} as const satisfies Record<string, readonly (keyof ChatSectionProps)[]>;

type Owners = { [Group in keyof typeof fields]: Pick<ChatSectionProps, (typeof fields)[Group][number]> };
type ViewProps = Pick<ChatSectionProps, (typeof fields)[keyof typeof fields][number]>;

/** Compose the Chat view from explicitly selected controller contracts. */
export function createChatSectionBindings(owners: Owners): ViewProps {
  return {
    ...pickViewProps(owners.panel, fields.panel),
    ...pickViewProps(owners.runtime, fields.runtime),
    ...pickViewProps(owners.drafts, fields.drafts),
    ...pickViewProps(owners.outbox, fields.outbox),
    ...pickViewProps(owners.inbox, fields.inbox),
    ...pickViewProps(owners.room, fields.room),
    ...pickViewProps(owners.mutations, fields.mutations),
    ...pickViewProps(owners.presentation, fields.presentation),
  };
}