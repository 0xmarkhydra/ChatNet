import { isValidElement } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it, vi } from "vitest";
import { createSecondaryPageSlots } from "./createSecondaryPageSlots";

const renders = vi.hoisted(() => ({ notifications: 0, contacts: 0, search: 0, discover: 0, market: 0 }));
vi.mock("../../features/notifications/components/NotificationsSection", () => ({
  default: () => { renders.notifications++; return <p>Notifications</p>; },
}));
vi.mock("../../features/contacts/components/UnifiedContactsPage", () => ({
  default: () => { renders.contacts++; return <p>Contacts</p>; },
}));
vi.mock("../../features/search/SearchResultsPage", () => ({
  default: () => { renders.search++; return <p>Search</p>; },
}));
vi.mock("../../features/discover/components/DiscoverSection", () => ({
  default: () => { renders.discover++; return <p>Discover</p>; },
}));
vi.mock("../../features/discover/components/MarketSection", () => ({
  default: () => { renders.market++; return <p>Market</p>; },
}));

describe("secondary feature page composition", () => {
  it("creates only the five secondary page slots without mounting inactive pages", () => {
    Object.keys(renders).forEach(key => { renders[key as keyof typeof renders] = 0; });
    const noop = vi.fn();
    const props = {
      session: { sessionId: "session-1", token: "token", user: { id: 1 } },
      request: noop, targetLanguage: "en", tab: "contacts",
      searchState: { phoneSearchLayout: true, globalSearch: "desktop", mobileQuery: "mobile", setGlobalSearch: noop, setMobileQuery: noop },
      contacts: { friends: [], friendRequests: [{ direction: "incoming" }, { direction: "outgoing" }] },
      contactActions: { actOnFriend: noop, declineFriendRequest: noop },
      friendSearch: { friendBusyIds: new Set(), friendQuery: "", setFriendQuery: noop, friendActionBusy: false },
      routes: { setContactsScreen: noop, setDesktopProfileSettings: noop },
      nearby: { nearbyUsers: [] }, nearbyActions: { findNearby: noop, stopNearby: noop },
      notificationConversations: [], mentions: { postMentions: [] },
      contactsContent: null, conversations: [], friendRelationship: noop,
      navigation: { switchTab: noop, setActiveConversationId: noop },
    } as unknown as Parameters<typeof createSecondaryPageSlots>[0];
    const slots = createSecondaryPageSlots(props);
    expect(Object.keys(slots)).toEqual(["notifications", "contacts", "search", "discover", "market"]);
    expect(Object.values(slots).every(isValidElement)).toBe(true);
    expect(renders).toEqual({ notifications: 0, contacts: 0, search: 0, discover: 0, market: 0 });
    expect(isValidElement(slots.contacts) && slots.contacts.props).toMatchObject({ userId: 1, incomingRequests: 1, mobileSearch: { query: "mobile" } });
    expect(isValidElement(slots.notifications) && slots.notifications.props).toMatchObject({ globalSearch: "" });
    expect(isValidElement(slots.discover) && slots.discover.props).toMatchObject({ globalSearch: "", interpretation: { accountId: 1, initialTarget: "en" } });
    const discover = createSecondaryPageSlots({ ...props, tab: "discover" });
    expect(isValidElement(discover.discover) && discover.discover.props).toMatchObject({ globalSearch: "mobile", scopedHeaderSearch: true });
    const desktop = createSecondaryPageSlots({ ...props, searchState: { ...props.searchState, phoneSearchLayout: false } });
    expect(isValidElement(desktop.notifications) && desktop.notifications.props).toMatchObject({ globalSearch: "desktop" });
    expect(renderToStaticMarkup(<>{slots.contacts}</>)).toContain("Contacts");
    expect(renders).toEqual({ notifications: 0, contacts: 1, search: 0, discover: 0, market: 0 });
  });
});