// @vitest-environment jsdom
import { act } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import { sourceCopyBundle } from "../../shared/i18n/locale";
import { useAppRuntimeLifecycle } from "./useAppRuntimeLifecycle";
import { useSessionKeepalive } from "./useSessionKeepalive";
import { useAppRealtime } from "./useAppRealtime";
import { useUnreadDocumentTitle } from "./useUnreadDocumentTitle";
import { useFeedRefreshInterval } from "./useFeedRefreshInterval";
import { useDesktopNotifications } from "../../features/chat/hooks/useDesktopNotifications";
import { useIncomingMessageAutoTranslation } from "../../features/chat/hooks/useIncomingMessageAutoTranslation";
import { restoreConversationFromNotification } from "../../features/chat/lib/conversationMembershipLifecycle";

vi.mock("./useSessionKeepalive", () => ({ useSessionKeepalive: vi.fn() }));
vi.mock("./useAppRealtime", () => ({ useAppRealtime: vi.fn() }));
vi.mock("./useUnreadDocumentTitle", () => ({ useUnreadDocumentTitle: vi.fn() }));
vi.mock("./useFeedRefreshInterval", () => ({ useFeedRefreshInterval: vi.fn() }));
vi.mock("../../features/chat/hooks/useDesktopNotifications", () => ({ useDesktopNotifications: vi.fn(() => ({ unreadCount: 4 })) }));
vi.mock("../../features/chat/hooks/useIncomingMessageAutoTranslation", () => ({ useIncomingMessageAutoTranslation: vi.fn() }));
vi.mock("../../features/chat/lib/conversationMembershipLifecycle", () => ({ restoreConversationFromNotification: vi.fn() }));

type Options = Parameters<typeof useAppRuntimeLifecycle>[0];
function fixture(): Options {
  const noop = vi.fn();
  const session = { sessionId: "A", token: "token", user: { id: 1, username: "me", displayName: "Me", email: "" } };
  // Lower-level hooks have independent tests. Mock their implementations and verify the lifecycle wiring.
  return {
    session, sessionRef: { current: session }, sessionClient: { check: noop, refresh: noop }, apiFetch: noop,
    setStatus: noop, responseCache: { current: {} }, purgeConversation: noop, logout: vi.fn(), setNotice: vi.fn(), tabRef: { current: "feed" },
    inbox: { conversationCategories: { applyAssignment: noop, refreshCategories: vi.fn(), refreshFiltered: vi.fn() },
      refreshConversations: noop, reconcileConversationMemberships: noop, revokedConversationIds: { current: new Set() },
      membershipSnapshot: { current: new Set() }, membershipEventSequence: { current: 0 }, membershipSyncSequence: { current: 0 }, setConversations: noop },
    feed: { refreshPosts: vi.fn(async () => {}), refreshStories: vi.fn(async () => {}) },
    contacts: { refreshFriendConnections: noop },
    panel: { activeConversationId: 7, activeConversationIdRef: { current: 7 }, activeChannelIdRef: { current: 0 } },
    activeConversationTypeRef: { current: "direct" },
    room: { refreshGroupMembers: noop, refreshPinnedMessages: noop, clearPinnedMessages: noop, setMessages: noop, messages: [] },
    runtime: { messageChanges: { current: new Set() }, pendingSend: { current: null }, messageReceipts: { current: new Map() }, setOutgoingMessage: noop },
    drafts: { setMessageDrafts: noop }, outbox: { confirmOutgoingMessage: noop },
    translation: { setTranslations: noop, translations: {}, effectiveAutoTranslate: true, effectiveTargetLanguage: "en", translationAttempted: { current: new Set() } },
    translationPreferencesLoaded: true, translateMessage: noop,
    sound: { messageSound: { current: null }, messageSoundEnabledRef: { current: true }, messageSoundEnabled: true },
    tab: "feed", pathname: "/feed", feedViewRef: { current: document.createElement("div") },
    switchTab: noop, selectConversation: noop,
  } as unknown as Options;
}

it("preserves lifecycle order, membership validation and feed refresh policy across session changes", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  vi.clearAllMocks();
  const root = createRoot(document.createElement("div"));
  const o = fixture();
  let result: ReturnType<typeof useAppRuntimeLifecycle> | undefined;
  function Probe({ options }: { options: Options }) { result = useAppRuntimeLifecycle(options); return null; }
  const render = (options: Options) => act(async () => root.render(<Probe options={options} />));
  try {
    await render(o);
    expect(result?.unreadCount).toBe(4);
    expect(useSessionKeepalive).toHaveBeenCalledWith("A", o.sessionRef, o.sessionClient, o.setStatus);
    expect(useUnreadDocumentTitle).toHaveBeenCalledWith(4);
    const order = [useSessionKeepalive, useDesktopNotifications, useUnreadDocumentTitle, useAppRealtime, useFeedRefreshInterval, useIncomingMessageAutoTranslation].map(mock => vi.mocked(mock).mock.invocationCallOrder[0]);
    expect(order).toEqual([...order].sort((a, b) => a - b));
    const realtime = vi.mocked(useAppRealtime).mock.lastCall![0];
    expect(realtime).toMatchObject({ session: o.session, revokedConversationIds: o.inbox.revokedConversationIds, onMessageConfirmed: o.outbox.confirmOutgoingMessage });
    realtime.expireSession();
    expect(o.logout).toHaveBeenCalledExactlyOnceWith(false);
    expect(o.setNotice).toHaveBeenCalledWith(sourceCopyBundle["copy.notifications.system.sessionRevoked"], "warning");
    expect(vi.mocked(o.logout).mock.invocationCallOrder[0]).toBeLessThan(vi.mocked(o.setNotice).mock.invocationCallOrder[0]);
    vi.mocked(useDesktopNotifications).mock.lastCall![0].onError("offline");
    expect(o.setNotice).toHaveBeenLastCalledWith("offline", "warning");
    realtime.onCategoriesChanged();
    expect(o.inbox.conversationCategories.refreshCategories).toHaveBeenCalledOnce();
    expect(o.inbox.conversationCategories.refreshFiltered).toHaveBeenCalledOnce();
    const conversation = { id: 7 } as Parameters<Parameters<typeof useDesktopNotifications>[0]["onOpen"]>[0];
    vi.mocked(useDesktopNotifications).mock.lastCall![0].onOpen(conversation);
    expect(restoreConversationFromNotification).toHaveBeenCalledWith(conversation, {
      revokedConversationIds: o.inbox.revokedConversationIds, membershipSnapshot: o.inbox.membershipSnapshot,
      setConversations: o.inbox.setConversations, switchTab: o.switchTab, selectConversation: o.selectConversation,
    });
    const refresh = vi.mocked(useFeedRefreshInterval).mock.lastCall![0];
    expect(refresh).toMatchObject({ enabled: true, sessionId: "A", sessionToken: "token" });
    await refresh.refreshPosts();
    expect(o.feed.refreshPosts).toHaveBeenLastCalledWith({ preserveOrder: false });
    o.feedViewRef.current!.scrollTop = 100;
    await refresh.refreshPosts();
    expect(o.feed.refreshPosts).toHaveBeenLastCalledWith({ preserveOrder: true });
    // Both legacy and canonical post deep links must preserve the feed order.
    o.feedViewRef.current!.scrollTop = 0;
    for (const pathname of ["/feed/posts/42", "/me/post/42"]) {
      await render({ ...o, pathname });
      await vi.mocked(useFeedRefreshInterval).mock.lastCall![0].refreshPosts();
      expect(o.feed.refreshPosts).toHaveBeenLastCalledWith({ preserveOrder: true });
    }
    await render({ ...o, feedViewRef: { current: null } });
    await vi.mocked(useFeedRefreshInterval).mock.lastCall![0].refreshPosts();
    expect(o.feed.refreshPosts).toHaveBeenLastCalledWith({ preserveOrder: true });

    // Navigation away from Feed must stop polling without stopping the authenticated runtime.
    await render({ ...o, tab: "chat" });
    expect(useSessionKeepalive).toHaveBeenLastCalledWith("A", o.sessionRef, o.sessionClient, o.setStatus);
    expect(useFeedRefreshInterval).toHaveBeenLastCalledWith(expect.objectContaining({ enabled: false, sessionId: "A", sessionToken: "token" }));
    expect(useAppRealtime).toHaveBeenLastCalledWith(expect.objectContaining({ session: o.session }));

    await render({ ...o, tab: "chat", session: null });
    expect(useSessionKeepalive).toHaveBeenLastCalledWith(null, o.sessionRef, o.sessionClient, o.setStatus);
    expect(useFeedRefreshInterval).toHaveBeenLastCalledWith(expect.objectContaining({ enabled: false, sessionId: null, sessionToken: null }));
    expect(useIncomingMessageAutoTranslation).toHaveBeenLastCalledWith(expect.objectContaining({ sessionId: null, userId: null, activeConversationId: 7 }));
  } finally {
    await act(async () => root.unmount());
    vi.unstubAllGlobals();
  }
});
