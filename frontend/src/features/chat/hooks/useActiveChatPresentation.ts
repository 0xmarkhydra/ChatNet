import { useMemo } from "react";
import type { Conversation, Message, MessageReaction, PinnedMessage } from "../types";
import type { GroupActivity, GroupActivityEvent } from "../types/groupActivities";

/** Derive the active room view without owning requests, drafts or mutation state. */
export function useActiveChatPresentation({ activeConversation, activeConversationId, selectedChannelId, userId, pinnedMessages, activities, events, groupActivityViewedId, messages, reactionPreviews }: {
  activeConversation: Conversation | null;
  activeConversationId: number | null;
  selectedChannelId: number;
  userId: number | undefined;
  pinnedMessages: PinnedMessage[];
  activities: GroupActivity[];
  events: GroupActivityEvent[];
  groupActivityViewedId: number | null;
  messages: Message[];
  reactionPreviews: Record<number, MessageReaction[]>;
}) {
  const conversationBlocked = Boolean(activeConversation?.type === 'direct' &&
    (activeConversation.blockedByMe || activeConversation.blockedByOther));
  const conversationType = activeConversation?.type;
  const pinnedItems = useMemo(() => [
    ...pinnedMessages.filter(item => (item.message.channelId || 0) === selectedChannelId).map((item) => ({ type: 'message' as const, pinnedAt: item.pinnedAt, message: item.message })),
    ...(conversationType === 'group' && selectedChannelId === 0
      ? activities.filter((item) => Boolean(item.pinnedAt))
        .map((activity) => ({ type: 'activity' as const, pinnedAt: activity.pinnedAt!, activity }))
      : []),
  ].sort((a, b) => Date.parse(b.pinnedAt) - Date.parse(a.pinnedAt)),
  [pinnedMessages, activities, conversationType, selectedChannelId]);
  const sortedGroupActivityEvents = useMemo(() => events.slice().reverse(), [events]);
  const viewedGroupActivity = activities.find(activity => activity.id === groupActivityViewedId) || null;
  const chatFriend =
    activeConversation?.type === "direct" &&
    activeConversation.otherUserId &&
    activeConversation.otherUserId !== userId
      ? {
          id: activeConversation.otherUserId,
          username: activeConversation.otherUsername || "",
          displayName: activeConversation.name,
          online: activeConversation.online,
        }
      : null;
  const roomMessages = useMemo(
    () => messages.filter(message => message.conversationId === activeConversationId && (message.channelId || 0) === selectedChannelId),
    [messages, activeConversationId, selectedChannelId],
  );
  const visibleMessages = useMemo(() => {
    if (!roomMessages.some(message => reactionPreviews[message.id])) return roomMessages;
    return roomMessages.map(message => {
      const preview = reactionPreviews[message.id];
      return preview ? { ...message, reactions: message.deleted ? [] : preview } : message;
    });
  }, [roomMessages, reactionPreviews]);
  return { conversationBlocked, pinnedItems, sortedGroupActivityEvents, viewedGroupActivity, chatFriend, visibleMessages };
}
