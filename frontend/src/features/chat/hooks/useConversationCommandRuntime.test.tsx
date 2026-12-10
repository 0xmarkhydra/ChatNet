// @vitest-environment jsdom
import { act } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import { SessionResponseCache } from "../../../shared/lib/sessionCache";
import { useConversationCommandRuntime } from "./useConversationCommandRuntime";
import { useConversationHistory } from "./useConversationHistory";
import { useConversationNotificationToggle } from "./useConversationNotificationToggle";
import { useGroupChannels } from "./useGroupChannels";

vi.mock("./useConversationHistory", () => ({ useConversationHistory: vi.fn() }));
vi.mock("./useConversationNotificationToggle", () => ({ useConversationNotificationToggle: vi.fn() }));
vi.mock("./useGroupChannels", () => ({ useGroupChannels: vi.fn() }));

it("preserves history eviction ordering and passes the same inbox and room state to commands", () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const root = createRoot(document.createElement("div"));
  const calls: string[] = [];
  const options: Parameters<typeof useConversationCommandRuntime>[0] = {
    inbox: {
      conversations: [], refreshConversations: vi.fn(), setConversations: vi.fn(),
      removeClearedConversation: vi.fn(id => { calls.push("inbox:" + id); }),
      conversationCategories: { removeClearedConversation: vi.fn(id => { calls.push("category:" + id); }) },
    },
    room: { setMessages: vi.fn(), setHasMoreMessages: vi.fn(), activeGroupMember: null,
      conversationListSearch: { retry: vi.fn(() => { calls.push("search"); }) } },
    panel: {
      activeConversationId: 7, activeConversationIdRef: { current: 7 }, setActiveConversationId: vi.fn(),
      historyActionBusy: false, setHistoryActionBusy: vi.fn(), setConversationDetailsOpen: vi.fn(),
      setMessageSearchOpen: vi.fn(), setReplyingTo: vi.fn(), setSharedContentOpen: vi.fn(),
      activeChannelIdRef: { current: 0 }, groupChannelBusy: false, groupChannels: [],
      setChannelSelection: vi.fn(), setGroupChannelBusy: vi.fn(), setGroupChannelState: vi.fn(), setMessageActionId: vi.fn(),
    },
    closeClearedRoute: id => { calls.push("route:" + id); },
    responseCache: { current: new SessionResponseCache() }, setTranslations: vi.fn(),
    activeConversation: null, messageScrollAtBottomRef: { current: true }, setChatSearchJump: vi.fn(),
    apiFetch: vi.fn(), setNotice: vi.fn(),
  };
  const history = { clearActiveConversationHistory: vi.fn(), clearSelectedConversationHistory: vi.fn() };
  const notifications = { notificationBusyId: null, toggleConversationNotifications: vi.fn() };
  const channels = { createGroupChannel: vi.fn(), selectGroupChannel: vi.fn(), refreshGroupChannels: vi.fn(), updateChannelAvatar: vi.fn() };
  vi.mocked(useConversationHistory).mockReturnValue(history);
  vi.mocked(useConversationNotificationToggle).mockReturnValue(notifications);
  vi.mocked(useGroupChannels).mockReturnValue(channels);
  let result!: ReturnType<typeof useConversationCommandRuntime>;
  function Probe() { result = useConversationCommandRuntime(options); return null; }
  try {
    act(() => root.render(<Probe />));
    expect(result).toEqual({ ...history, ...notifications, ...channels });
    const historyDeps = vi.mocked(useConversationHistory).mock.lastCall![0];
    expect(historyDeps.setMessages).toBe(options.room.setMessages);
    expect(historyDeps.activeConversationIdRef).toBe(options.panel.activeConversationIdRef);
    historyDeps.onHistoryCleared(7);
    expect(calls).toEqual(["route:7", "inbox:7", "category:7", "search"]);
    expect(vi.mocked(useConversationNotificationToggle).mock.lastCall![0].setConversations).toBe(options.inbox.setConversations);
    const channelDeps = vi.mocked(useGroupChannels).mock.lastCall![0];
    expect(channelDeps.setHasMoreMessages).toBe(options.room.setHasMoreMessages);
    expect(channelDeps.activeChannelIdRef).toBe(options.panel.activeChannelIdRef);
    expect(channelDeps.setChatSearchJump).toBe(options.setChatSearchJump);
    expect(channelDeps.setConversations).toBe(options.inbox.setConversations);
  } finally { act(() => root.unmount()); vi.unstubAllGlobals(); vi.clearAllMocks(); }
});
