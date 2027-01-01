import type { FriendConnection, FriendSearchResult } from "../types";
import { selectFriendRelationship } from "./friendRelationship";

export function mergeContactSearchResults(
  query: string,
  friends: readonly FriendConnection[],
  requests: readonly FriendConnection[],
  results: readonly FriendSearchResult[],
): FriendSearchResult[] {
  if (friends.length === 0 && requests.length === 0) return results.slice();
  const normalized = query.trim().replace(/^@/, "").toLocaleLowerCase("vi-VN");
  const merged: FriendSearchResult[] = normalized ? [] : [...friends, ...requests];
  const localIds = new Set<number>();

  if (!normalized) {
    for (const friend of merged) localIds.add(friend.id);
  } else {
    for (const contacts of [friends, requests]) {
      for (const friend of contacts) {
        if (!`${friend.displayName} ${friend.username}`.toLocaleLowerCase("vi-VN").includes(normalized)) continue;
        merged.push(friend);
        localIds.add(friend.id);
      }
    }
  }
  // Suppress only results shadowed by a matching local relationship; preserve order and duplicates.
  for (const friend of results) {
    if (!localIds.has(friend.id)) merged.push(friend);
  }
  return merged;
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
