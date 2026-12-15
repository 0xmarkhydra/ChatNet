import { expect, it, vi } from "vitest";
import { createContactsViewBindings } from "./createContactsViewBindings";

it("preserves contact loading, retry, search and embedded-call contracts without leaking controller state", () => {
  const refreshFriendConnections = vi.fn(async () => {});
  const openBlockedFriendConversation = vi.fn(async () => {});
  const setFriendSearchRetry = vi.fn();
  const options: Parameters<typeof createContactsViewBindings>[0] = {
    data: { friendRequests: [], friends: [], contactMetadata: {}, friendSyncBusy: true, friendSyncSessionId: "old", friendSyncError: "retry", refreshFriendConnections },
    search: { friendQuery: "", setFriendQuery: vi.fn(), friendSearching: true, friendSearchError: false, setFriendSearchRetry, friendBusyIds: new Set(), setFriendMenuId: vi.fn(), friendMenuId: null, friendResults: [] },
    actions: { actOnFriend: vi.fn(), blockContact: vi.fn(), unblockContact: vi.fn(), openBlockedFriendConversation, reportContact: vi.fn(), declineFriendRequest: vi.fn(), changePersonalContact: vi.fn(), removeAcceptedFriend: vi.fn() },
    sessionId: "current", screen: "directory", onScreenChange: vi.fn(), contactSearchResults: [], friendRelationship: () => "none",
    onSettings: vi.fn(), openDirectByUsername: vi.fn(), setFriendPreview: vi.fn(), connectionUrl: "", onScanQr: vi.fn(),
    embeddedInCalls: false, callConversations: [], onOpenCallChat: vi.fn(),
  };
  const props = createContactsViewBindings(options);
  expect(props.friendsLoading).toBe(true);
  expect(props.friendsError).toBe("retry");
  expect(props.suggestionsLoading).toBe(true);
  expect(props.callConversations).toBeUndefined();
  expect(props).not.toHaveProperty("friendSyncSessionId");
  props.onRetryFriends();
  props.onRetrySuggestions();
  props.onOpenBlockedChat(9);
  expect(refreshFriendConnections).toHaveBeenCalledOnce();
  expect(setFriendSearchRetry.mock.calls[0][0](2)).toBe(3);
  expect(openBlockedFriendConversation).toHaveBeenCalledWith(9);
  const embedded = createContactsViewBindings({ ...options, embeddedInCalls: true, data: { ...options.data, friendSyncSessionId: "current" } });
  expect(embedded.friendsLoading).toBe(false);
  expect(embedded.callConversations).toBe(options.callConversations);
});
