import { useMemo } from "react";
import { useLatest } from "../../../shared/hooks/useLatest";
import type { Session } from "../../../shared/types/session";
import { withContactNicknames } from "../lib/conversationRailSelectors";
import { useChatRouteConversation } from "./useChatRouteConversation";
import { useGroupChannelLiveSync } from "./useGroupChannelLiveSync";
import { useGroupActivities } from "./useGroupActivities";
import { useActiveChatPresentation } from "./useActiveChatPresentation";
import { useConversationViewReset } from "./useConversationViewReset";
import type { useChatInboxRuntime } from "./useChatInboxRuntime";
import type { useChatRoomRuntime } from "./useChatRoomRuntime";
import type { useChatPanelState } from "./useChatPanelState";
import type { useChatMessageRuntime } from "./useChatMessageRuntime";

type Route = Parameters<typeof useChatRouteConversation>[0];
type Channels = Parameters<typeof useGroupChannelLiveSync>[0];
type Options = Pick<Route, "sessionRef" | "request" | "onUnavailable" | "onError"> & Pick<Channels, "setNotice"> & {
  session: Session;
  routeConversationId: number | null;
  inbox: Pick<ReturnType<typeof useChatInboxRuntime>, "conversations" | "setConversations" | "revokedConversationIds" | "membershipSnapshot">;
  room: Pick<ReturnType<typeof useChatRoomRuntime>, "messages" | "pinnedMessages" | "messagesPagingBusy" | "setHasMoreMessages" | "setMessagesLoadingMore" | "setGroupMembers">;
  panel: Pick<ReturnType<typeof useChatPanelState>, "activeConversationId" | "activeConversationIdRef" | "selectedChannelId" | "groupActivityViewedId" | "setGroupChannelState" | "setChannelSelection">;
  runtime: Pick<ReturnType<typeof useChatMessageRuntime>, "reactionPreviews" | "messageScrollAtBottom">;
  contactMetadata: Parameters<typeof withContactNicknames>[1];
};

/** Resolve one active room and share its identity across route lookup, group subscriptions and view projections. */
export function useActiveChatRuntime({ session, sessionRef, request, setNotice, routeConversationId, inbox, room, panel, runtime, contactMetadata, onUnavailable, onError }: Options) {
  const { conversations, setConversations, revokedConversationIds, membershipSnapshot } = inbox;
  const { activeConversationId, selectedChannelId, groupActivityViewedId } = panel;
  const displayConversations = useMemo(
    () => withContactNicknames(conversations, contactMetadata),
    [conversations, contactMetadata],
  );
  const activeConversation = displayConversations.find(item => item.id === activeConversationId) ?? null;
  useChatRouteConversation({
    conversationId: routeConversationId, known: activeConversation?.id === routeConversationId,
    sessionId: session.sessionId, sessionRef, request, setConversations,
    revokedIds: revokedConversationIds, membershipIds: membershipSnapshot, onUnavailable, onError,
  });
  const activeConversationTypeRef = useLatest(activeConversation?.type ?? null);
  const groupConversationId = activeConversation?.type === "group" ? activeConversation.id : null;
  const { groupChannelUnreadAvailable } = useGroupChannelLiveSync({
    groupConversationId, sessionToken: session.token, request, setNotice, setConversations,
    setGroupChannelState: panel.setGroupChannelState, setChannelSelection: panel.setChannelSelection,
  });
  const groupActivities = useGroupActivities(groupConversationId, session.sessionId, request);
  const chatPresentation = useActiveChatPresentation({
    activeConversation, activeConversationId, selectedChannelId, userId: session.user.id,
    pinnedMessages: room.pinnedMessages, activities: groupActivities.activities, events: groupActivities.events,
    groupActivityViewedId, messages: room.messages, reactionPreviews: runtime.reactionPreviews,
  });
  useConversationViewReset(activeConversationId, {
    activeConversationIdRef: panel.activeConversationIdRef,
    messageScrollAtBottom: runtime.messageScrollAtBottom,
    messagesPagingBusy: room.messagesPagingBusy,
    setHasMoreMessages: room.setHasMoreMessages,
    setMessagesLoadingMore: room.setMessagesLoadingMore,
    setGroupMembers: room.setGroupMembers,
  });
  return { displayConversations, activeConversation, activeConversationTypeRef, groupChannelUnreadAvailable, groupActivities, chatPresentation };
}
