import { useConversationHistory, type UseConversationHistoryDeps } from "./useConversationHistory";
import { useConversationNotificationToggle } from "./useConversationNotificationToggle";
import { useGroupChannels, type UseGroupChannelsDeps } from "./useGroupChannels";
import type { useChatInboxRuntime } from "./useChatInboxRuntime";
import type { useChatRoomRuntime } from "./useChatRoomRuntime";
import type { useChatPanelState } from "./useChatPanelState";

type InboxState = ReturnType<typeof useChatInboxRuntime>;
type RoomState = ReturnType<typeof useChatRoomRuntime>;
type Inbox = Pick<InboxState, "conversations" | "refreshConversations" | "removeClearedConversation" | "setConversations"> & {
  conversationCategories: Pick<InboxState["conversationCategories"], "removeClearedConversation">;
};
type Room = Pick<RoomState, "setMessages" | "setHasMoreMessages" | "activeGroupMember"> & {
  conversationListSearch: Pick<RoomState["conversationListSearch"], "retry">;
};
type Panel = Pick<ReturnType<typeof useChatPanelState>, "activeConversationId" | "activeConversationIdRef" | "setActiveConversationId" | "historyActionBusy" | "setHistoryActionBusy" | "setConversationDetailsOpen" | "setMessageSearchOpen" | "setReplyingTo" | "setSharedContentOpen" | "activeChannelIdRef" | "groupChannelBusy" | "groupChannels" | "setChannelSelection" | "setGroupChannelBusy" | "setGroupChannelState" | "setMessageActionId">;
type Wiring = Pick<UseConversationHistoryDeps, "responseCache" | "setTranslations"> &
  Pick<UseGroupChannelsDeps, "activeConversation" | "messageScrollAtBottomRef" | "setChatSearchJump"> &
  Pick<Parameters<typeof useConversationNotificationToggle>[0], "apiFetch" | "setNotice">;

type Options = Wiring & { inbox: Inbox; room: Room; panel: Panel; closeClearedRoute: (id: number) => void };

/** Keep history eviction, notification commands and channel commands on the same room/inbox state. */
export function useConversationCommandRuntime({ inbox, room, panel, closeClearedRoute, ...wiring }: Options) {
  const history = useConversationHistory({
    ...panel,
    conversations: inbox.conversations,
    refreshConversations: inbox.refreshConversations,
    setMessages: room.setMessages,
    setHasMoreMessages: room.setHasMoreMessages,
    responseCache: wiring.responseCache,
    setTranslations: wiring.setTranslations,
    onHistoryCleared: id => {
      closeClearedRoute(id);
      inbox.removeClearedConversation(id);
      inbox.conversationCategories.removeClearedConversation(id);
      room.conversationListSearch.retry();
    },
  });
  const notifications = useConversationNotificationToggle({
    apiFetch: wiring.apiFetch, setNotice: wiring.setNotice, setConversations: inbox.setConversations,
  });
  const channels = useGroupChannels({
    ...panel,
    activeConversation: wiring.activeConversation,
    activeGroupMember: room.activeGroupMember,
    setConversations: inbox.setConversations,
    messageScrollAtBottomRef: wiring.messageScrollAtBottomRef,
    setChatSearchJump: wiring.setChatSearchJump,
    setHasMoreMessages: room.setHasMoreMessages,
  });
  return { ...history, ...notifications, ...channels };
}
