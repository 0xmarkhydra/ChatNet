import { expect, it, vi } from "vitest";
import { createChatOverlayPresentation } from "./createChatOverlayPresentation";

vi.mock("../../features/chat/components/ChatShareDialogs", () => ({ default: () => null }));
vi.mock("../../features/chat/components/GroupInviteJoinDialog", () => ({ default: () => null }));

it("preserves share props and refreshes the inbox before navigating from an invitation", async () => {
  const events: string[] = [];
  let resolveRefresh!: () => void;
  const refreshConversations = vi.fn(() => new Promise<void>(resolve => { resolveRefresh = resolve; }));
  const dismissShareTarget = vi.fn();
  const target = { kind: "post", url: "https://example.test/posts/42" } as const;
  const inbox = { conversations: [], hasMoreConversations: true, conversationLoadingMore: false, loadMoreConversations: vi.fn(), refreshConversations };
  const workspace = { newChatMode: "group" as const, setNewChatMode: vi.fn(), chatCreateError: "", setChatCreateError: vi.fn() };
  const contacts = { friendQuery: "alice", setFriendQuery: vi.fn() };
  const createGroup = vi.fn(async () => {});
  const group = { ownerId: 10, workspace, contacts, createGroup, friends: [
    { id: 1, username: "alice", displayName: "Alice", status: "accepted" },
    { id: 2, username: "bob", displayName: "Bob", status: "pending" },
  ] };
  const overlays = createChatOverlayPresentation({
    group,
    panel: { shareTarget: target, dismissShareTarget }, inbox,
    switchTab: tab => { events.push("switch:" + tab); },
    setTab: tab => { events.push("set:" + tab); },
    selectConversation: id => { events.push("conversation:" + id); },
    request: vi.fn(), notify: vi.fn(), uploadFiles: vi.fn(), onPostSent: vi.fn(),
  });
  expect(overlays.groupCreator?.friends.map(friend => friend.id)).toEqual([1]);
  expect(overlays.groupCreator?.query).toBe("alice");
  await overlays.groupCreator?.onCreate("Team", ["alice"]);
  expect(createGroup).toHaveBeenCalledWith("Team", ["alice"]);
  overlays.groupCreator?.onClose();
  expect(workspace.setNewChatMode).toHaveBeenCalledWith("none");
  expect(contacts.setFriendQuery).toHaveBeenCalledWith("");
  expect(workspace.setChatCreateError).toHaveBeenCalledWith("");
  expect(overlays.share.props).toMatchObject({ target, conversations: inbox.conversations, hasMore: true, loadingMore: false, onDismiss: dismissShareTarget, loadMore: inbox.loadMoreConversations });
  overlays.share.props.onOpenConversation(7);
  expect(events).toEqual(["switch:chat", "conversation:7"]);
  events.length = 0;
  const joined = overlays.invite.props.onJoined(42);
  expect(refreshConversations).toHaveBeenCalledOnce();
  expect(events).toEqual([]);
  resolveRefresh();
  await joined;
  expect(events).toEqual(["set:chat", "conversation:42"]);
});
