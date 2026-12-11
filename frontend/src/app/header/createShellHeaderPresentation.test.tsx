import { expect, it, vi } from "vitest";
import { createShellHeaderPresentation } from "./createShellHeaderPresentation";
import type { ComponentProps, ReactElement } from "react";
import type AppShellHeader from "./AppShellHeader";

vi.mock("./AppShellHeader", () => ({ default: () => null }));
vi.mock("../../features/chat/components/ConversationCategories", () => ({ default: () => null }));

it("preserves header visibility and delegates quick-create, community and profile actions", () => {
  const options: Parameters<typeof createShellHeaderPresentation>[0] = {
    routes: { tab: "chat", setTab: vi.fn(), contactsScreen: "directory", desktopProfileSettings: false, setDesktopProfileSettings: vi.fn(), visitorUsername: null },
    profile: { profileMedia: null, isProfileDesktop: false, profileEditorOpen: false, setProfileTimelineOpen: vi.fn(), setProfileComposerOpen: vi.fn() },
    feed: { feedFilter: "all", feedCommunitiesOpen: false, setFeedFilter: vi.fn(), setFeedCommunitiesOpen: vi.fn(), setActivePostId: vi.fn(), setFeedComposerOpen: vi.fn(), setFeedCheckInOpen: vi.fn() },
    group: { groupWorkspaceMode: "list", groupCreateStep: 1, quickCreateOpen: true, setChatCreateError: vi.fn(), setGroupCreateStep: vi.fn(), setGroupWorkspaceMode: vi.fn(), setQuickCreateOpen: vi.fn(), setNewChatMode: vi.fn() },
    chatSearch: { chatListFilter: "all", setChatListFilter: vi.fn() },
    mobileSearch: { mobileChatHeaderActionsRef: { current: null } },
    categories: { categories: [], folderOrder: [], moveFolder: vi.fn(), selected: null, select: vi.fn(), items: [], hasMore: false, loading: false, busy: false, error: "", listError: "", load: vi.fn(), save: vi.fn(), remove: vi.fn(), assign: vi.fn(), refreshCategories: vi.fn(), refreshFiltered: vi.fn(), removeClearedConversation: vi.fn(), applyAssignment: vi.fn() },
    user: { id: 1, email: "", username: "me", displayName: "Account" },
    name: "me", desktopSection: null, hasActiveConversation: false,
    translationSettingsOpen: false, searchResults: false, desktopProfileOverview: false, mobileSettingsOpen: false,
    mobileChatHeader: true, quickSearch: null, notifications: { notificationCount: 1, notificationBadgeText: "1" },
    switchTab: vi.fn(), setFriendQuery: vi.fn(), scanQr: vi.fn(), openConnect: vi.fn(),
  };
  function props(o = options) {
    return (createShellHeaderPresentation(o) as ReactElement<ComponentProps<typeof AppShellHeader>>).props;
  }
  expect(createShellHeaderPresentation({ ...options, searchResults: true })).toBeNull();
  expect(createShellHeaderPresentation({ ...options, mobileSettingsOpen: true })).toBeNull();
  expect(createShellHeaderPresentation({ ...options, routes: { ...options.routes, tab: "market" } })).toBeNull();
  expect(createShellHeaderPresentation({ ...options, routes: { ...options.routes, tab: "profile" }, desktopProfileOverview: true })).toBeNull();
  const p = props();
  expect(p.actions.chat.mobileMenu?.filter).toBe("all");
  p.actions.chat.onNewGroup();
  expect(options.setFriendQuery).toHaveBeenCalledWith("");
  expect(options.group.setChatCreateError).toHaveBeenCalledWith("");
  expect(options.group.setNewChatMode).toHaveBeenCalledWith("group");
  expect(options.group.setQuickCreateOpen).toHaveBeenCalledWith(false);
  p.actions.chat.onCreateCommunity();
  expect(options.group.setGroupCreateStep).toHaveBeenCalledWith(1);
  expect(options.group.setGroupWorkspaceMode).toHaveBeenCalledWith("create");
  p.actions.feed.onToggleCommunities();
  expect(options.feed.setActivePostId).toHaveBeenCalledWith(null);
  expect(options.feed.setFeedComposerOpen).toHaveBeenCalledWith(false);
  expect(options.feed.setFeedCheckInOpen).toHaveBeenCalledWith(false);
  props({ ...options, routes: { ...options.routes, tab: "profile" } }).account.onClick();
  expect(options.routes.setDesktopProfileSettings).toHaveBeenCalledWith(true);
  expect(options.profile.setProfileTimelineOpen).toHaveBeenCalledWith(false);
});
