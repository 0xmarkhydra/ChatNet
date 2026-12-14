import type { ComponentProps } from "react";
import type AppSidebar from "./AppSidebar";
import type BottomNavigation from "./BottomNavigation";
import type { Session } from "../../shared/types/session";
import type { useFeedUiState } from "../../features/feed/hooks/useFeedUiState";
import type { useProfileState } from "../../features/profile/hooks/useProfileState";

type Sidebar = ComponentProps<typeof AppSidebar>;
type Dock = ComponentProps<typeof BottomNavigation>;
type Options = Pick<Dock, "tab" | "t" | "unreadTotal" | "switchTab"> &
  Pick<Sidebar, "notificationCount" | "settingsActive" | "searchActive" | "onSearch" | "onScreenshot" | "screenshotBusy"> & {
    user: Session["user"];
    desktopSection: Sidebar["section"];
    feed: Pick<ReturnType<typeof useFeedUiState>, "feedFilter" | "setFeedFilter">;
    profile: Pick<ReturnType<typeof useProfileState>, "profileMedia" | "setProfileTimelineOpen">;
    openSettings: () => void;
  };

export function createShellNavigationBindings({ user, tab, t, unreadTotal, switchTab, desktopSection, feed, profile, openSettings, ...sidebar }: Options): { sidebar: Sidebar; dock: Dock } {
  const shared = {
    tab, t, unreadTotal, username: user.username,
    displayName: profile.profileMedia?.displayName || user.displayName || user.username,
  };
  return {
    sidebar: {
      ...sidebar, ...shared,
      section: tab === "chat" ? desktopSection : null,
      feedSaved: feed.feedFilter === "saved",
      onNavigate: switchTab,
      onSaved: () => { switchTab("feed"); feed.setFeedFilter("saved"); },
      onSettings: () => { switchTab("profile"); openSettings(); profile.setProfileTimelineOpen(false); },
    },
    dock: {
      ...shared,
      switchTab: next => { switchTab(next); if (next === "profile") profile.setProfileTimelineOpen(true); },
    },
  };
}
