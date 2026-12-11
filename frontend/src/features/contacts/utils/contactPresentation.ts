import type { FriendConnection, FriendSearchResult } from "../types";
import { selectFriendRelationship } from "./friendRelationship";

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

/** Resolve relationships and search from the same contact snapshot. */
export function createContactPresentation(
  data: { friends: FriendConnection[]; friendRequests: FriendConnection[] },
  search: { friendQuery: string; friendResults: FriendSearchResult[] },
) {
  return {
    contactSearchResults: mergeContactSearchResults(search.friendQuery, data.friends, data.friendRequests, search.friendResults),
    friendRelationship: (id: number) => selectFriendRelationship(id, data.friends, data.friendRequests),
  };
}
