// @vitest-environment jsdom
import { act, type ComponentProps } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import AppShellHeader from "./AppShellHeader";

it("preserves feed tabs, search placement, account variant and caller actions across tabs", () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const host = document.createElement("div");
  const root = createRoot(host);
  const onClick = vi.fn();
  const onChange = vi.fn();
  const onToggleCommunities = vi.fn();
  const noop = () => {};
  const props: ComponentProps<typeof AppShellHeader> = {
    title: {
      tab: "feed", desktopSection: null, translationSettingsOpen: false,
      groupWorkspaceMode: "list", groupCreateStep: 1, contactsDirectory: false,
      profileSettings: false, profileDesktop: true, profileEditing: false,
    },
    actions: {
      notificationCount: 2, notificationBadgeText: "2", onOpenNotifications: noop,
      chat: { quickCreateOpen: false, onScanQr: noop, onCreateCommunity: noop,
        onToggleQuickCreate: noop, onCloseQuickCreate: noop, onConnect: noop,
        onNewDirect: noop, onNewGroup: noop },
      feed: { communitiesOpen: false, onToggleCommunities },
      profile: { onNewPost: noop }, notifications: { onNewPost: noop },
      contacts: { onAddFriend: noop },
    },
    account: { username: "alice", displayName: "Alice", onClick },
    feedTabs: { filter: "following", onChange },
    quickSearch: <input aria-label="search" />,
    mobileChatHeader: false,
  };
  try {
    act(() => root.render(<AppShellHeader {...props} />));
    expect(host.querySelector(".appbar-feed-mobile input")).not.toBeNull();
    expect(host.querySelector(".appbar-feed-desktop [aria-selected=true]")?.textContent).toBe("Đang theo dõi");
    act(() => host.querySelectorAll<HTMLButtonElement>('[role="tab"]')[2].click());
    expect(onChange).toHaveBeenCalledWith("nearby");
    act(() => host.querySelector<HTMLButtonElement>(".social-feed-header-community")?.click());
    expect(onToggleCommunities).toHaveBeenCalledOnce();
    expect(host.querySelector(".social-feed-header-account.app-header-account-desktop-only")).toBeNull();

    act(() => root.render(<AppShellHeader {...props} title={{ ...props.title, tab: "profile" }} />));
    expect(host.querySelector(".appbar-feed-desktop")).toBeNull();
    expect(host.querySelector(".appbar-center input")).not.toBeNull();
    const account = host.querySelector<HTMLButtonElement>(".profile-page-header-account");
    expect(account).not.toBeNull();
    act(() => account?.click());
    expect(onClick).toHaveBeenCalledOnce();

    act(() => root.render(<AppShellHeader {...props} title={{ ...props.title, tab: "chat" }} />));
    expect(host.querySelector(".app-header-account-desktop-only")).not.toBeNull();
    expect(host.querySelector(".appbar-mobile-controls")).toBeNull();
  } finally {
    act(() => root.unmount());
    vi.unstubAllGlobals();
  }
});
