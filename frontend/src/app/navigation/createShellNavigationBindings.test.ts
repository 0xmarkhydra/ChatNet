import { expect, it, vi } from "vitest";
import { createShellNavigationBindings } from "./createShellNavigationBindings";

it("keeps desktop and mobile identity and route actions consistent", () => {
  const events: string[] = [];
  const options: Parameters<typeof createShellNavigationBindings>[0] = {
    user: { id: 1, email: "", username: "me", displayName: "Account" },
    tab: "chat", desktopSection: "groups", t: key => key, unreadTotal: 3,
    switchTab: tab => { events.push(tab); }, notificationCount: 2,
    settingsActive: false, searchActive: false,
    feed: { feedFilter: "saved", setFeedFilter: value => { events.push(String(value)); } },
    profile: { profileMedia: { username: "me", displayName: "Profile", avatarSet: false, coverSet: false, updatedAt: "" }, setProfileTimelineOpen: value => { events.push(String(value)); } },
    openSettings: () => { events.push("settings"); },
    onSearch: vi.fn(),
  };
  const { sidebar, dock } = createShellNavigationBindings(options);
  expect(sidebar.section).toBe("groups");
  expect(sidebar.feedSaved).toBe(true);
  expect(sidebar.displayName).toBe("Profile");
  expect(dock.displayName).toBe(sidebar.displayName);
  sidebar.onSaved();
  sidebar.onSettings();
  dock.switchTab("profile");
  expect(events).toEqual(["feed", "saved", "profile", "settings", "false", "profile", "true"]);
  expect(createShellNavigationBindings({ ...options, tab: "feed", profile: { ...options.profile, profileMedia: null } }).sidebar).toMatchObject({ section: null, displayName: "Account" });
});
