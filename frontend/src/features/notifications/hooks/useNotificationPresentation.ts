import { useMemo } from "react";
import type { FriendConnection } from "../../contacts";
import type { PostMentionNotification } from "../../feed";
import { useUnreadNotificationConversations } from "./useUnreadNotificationConversations";
import { buildNotificationItems, countUnreadNotificationItems } from "../utils/notification-items";
import { formatNotificationBadge } from "../utils/notification-count";

/** Use the unread server projection for the notification page and its badge. */
export function useNotificationPresentation({ friendRequests, postMentions, ...source }: Parameters<typeof useUnreadNotificationConversations>[0] & {
  friendRequests: FriendConnection[];
  postMentions: PostMentionNotification[];
}) {
  const notificationConversations = useUnreadNotificationConversations(source);
  const notificationItemCount = useMemo(() => countUnreadNotificationItems(buildNotificationItems(friendRequests, notificationConversations, postMentions)), [friendRequests, notificationConversations, postMentions]);
  const notificationBadgeText = formatNotificationBadge(notificationItemCount);
  return { notificationConversations, notificationItemCount, notificationBadgeText };
}