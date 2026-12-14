// @vitest-environment jsdom
import { act } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import { useActiveChatRuntime } from "./useActiveChatRuntime";
import { useChatRouteConversation } from "./useChatRouteConversation";
import { useGroupChannelLiveSync } from "./useGroupChannelLiveSync";
import { useGroupActivities } from "./useGroupActivities";
import type { Conversation } from "../types";

vi.mock("./useChatRouteConversation", () => ({ useChatRouteConversation: vi.fn() }));
vi.mock("./useGroupChannelLiveSync", () => ({ useGroupChannelLiveSync: vi.fn(() => ({ groupChannelUnreadAvailable: true })) }));
vi.mock("./useGroupActivities", () => ({ useGroupActivities: vi.fn(() => ({ activities: [], events: [], error: "", refresh: vi.fn(), create: vi.fn(), vote: vi.fn(), setPin: vi.fn() })) }));

type Options = Parameters<typeof useActiveChatRuntime>[0];
const direct = { id: 7, type: "direct", name: "Alice", otherUserId: 2, otherUsername: "alice", unreadCount: 0, createdAt: "" } as Conversation;
const group = { id: 8, type: "group", name: "Group", unreadCount: 0, createdAt: "" } as Conversation;

it("uses one active identity for URL lookup, nickname, channel subscriptions and activities", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  vi.clearAllMocks();
  const root = createRoot(document.createElement("div"));
  const session = { sessionId: "A", token: "token", user: { id: 1, username: "me", displayName: "Me", email: "" } };
  const options: Options = {
    session, sessionRef: { current: session }, request: vi.fn(), setNotice: vi.fn(),
    routeConversationId: 7,
    inbox: { conversations: [direct, group], setConversations: vi.fn(), revokedConversationIds: { current: new Set() }, membershipSnapshot: { current: new Set([7, 8]) } },
    panel: { activeConversationId: 7, activeConversationIdRef: { current: null }, selectedChannelId: 0, groupActivityViewedId: null, setGroupChannelState: vi.fn(), setChannelSelection: vi.fn() },
    room: { messages: [], pinnedMessages: [], messagesPagingBusy: { current: true }, setHasMoreMessages: vi.fn(), setMessagesLoadingMore: vi.fn(), setGroupMembers: vi.fn() }, runtime: { reactionPreviews: {}, messageScrollAtBottom: { current: false } },
    contactMetadata: { 2: { nickname: "Al" } }, onUnavailable: vi.fn(), onError: vi.fn(),
  };
  let current!: ReturnType<typeof useActiveChatRuntime>;
  function Probe({ options }: { options: Options }) { current = useActiveChatRuntime(options); return null; }
  const render = (o: Options) => act(async () => root.render(<Probe options={o} />));
  try {
    await render(options);
    expect(current.activeConversation?.name).toBe("Al");
    expect(options.panel.activeConversationIdRef.current).toBe(7);
    expect(options.room.messagesPagingBusy.current).toBe(false);
    expect(options.runtime.messageScrollAtBottom.current).toBe(true);
    expect(options.room.setGroupMembers).toHaveBeenCalledWith([]);
    expect(direct.name).toBe("Alice");
    expect(current.chatPresentation.chatFriend).toMatchObject({ id: 2, displayName: "Al" });
    expect(current.activeConversationTypeRef.current).toBe("direct");
    expect(useChatRouteConversation).toHaveBeenLastCalledWith(expect.objectContaining({ conversationId: 7, known: true, revokedIds: options.inbox.revokedConversationIds, membershipIds: options.inbox.membershipSnapshot }));
    expect(useGroupChannelLiveSync).toHaveBeenLastCalledWith(expect.objectContaining({ groupConversationId: null }));
    options.room.messagesPagingBusy.current = true;
    await render({ ...options, routeConversationId: 8, panel: { ...options.panel, activeConversationId: 8 } });
    expect(options.panel.activeConversationIdRef.current).toBe(8);
    expect(options.room.messagesPagingBusy.current).toBe(false);
    expect(current.activeConversationTypeRef.current).toBe("group");
    expect(current.chatPresentation.chatFriend).toBeNull();
    expect(useGroupChannelLiveSync).toHaveBeenLastCalledWith(expect.objectContaining({ groupConversationId: 8, sessionToken: "token" }));
    expect(useGroupActivities).toHaveBeenLastCalledWith(8, "A", options.request);
    await render({ ...options, routeConversationId: 99, panel: { ...options.panel, activeConversationId: 99 } });
    expect(current.activeConversation).toBeNull();
    expect(current.activeConversationTypeRef.current).toBeNull();
    expect(useChatRouteConversation).toHaveBeenLastCalledWith(expect.objectContaining({ conversationId: 99, known: false }));
    expect(useGroupActivities).toHaveBeenLastCalledWith(null, "A", options.request);
    expect(useGroupChannelLiveSync).toHaveBeenLastCalledWith(expect.objectContaining({ groupConversationId: null }));
  } finally {
    await act(async () => root.unmount());
    vi.unstubAllGlobals();
  }
});
