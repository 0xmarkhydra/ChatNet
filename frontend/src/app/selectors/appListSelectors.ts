import type { FriendConnection, FriendSearchResult } from "../../features/contacts/types";
export { withContactNicknames, selectChatListConversations, sortChatListConversations, type ChatListFilter } from "../../features/chat/lib/conversationRailSelectors";

export function mergeContactSearchResults(
  query: string,
  friends: readonly FriendConnection[],
  requests: readonly FriendConnection[],
  results: readonly FriendSearchResult[],
): FriendSearchResult[] {
  const normalized = query.trim().replace(/^@/, "").toLocaleLowerCase("vi-VN");
  const localMatches = [...friends, ...requests].filter((friend) =>
    `${friend.displayName} ${friend.username}`.toLocaleLowerCase("vi-VN").includes(normalized),
  );
  const localIds = new Set(localMatches.map((friend) => friend.id));
  return [...localMatches, ...results.filter((friend) => !localIds.has(friend.id))];
}
