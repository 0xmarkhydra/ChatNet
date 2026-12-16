// @vitest-environment jsdom
import { act, isValidElement, type ReactElement } from "react";
import { createRoot } from "react-dom/client";
import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it, vi } from "vitest";
import { createSecondaryPageSlots } from "./createSecondaryPageSlots";

const renders = vi.hoisted(() => ({ notifications: 0, contacts: 0, search: 0, discover: 0, market: 0 }));
const loads = vi.hoisted(() => ({ notifications: 0, discover: 0, search: 0 }));
const gate = vi.hoisted(() => {
  let release!: () => void;
  const pending = new Promise<void>(resolve => { release = resolve; });
  return { pending, release };
});
vi.mock("../../features/notifications/components/NotificationsSection", () => {
  loads.notifications++;
  throw new Error("simulated chunk failure");
});
vi.mock("../../features/contacts/components/UnifiedContactsPage", () => ({
  default: () => { renders.contacts++; return <p>Contacts</p>; },
}));
vi.mock("../../features/search/SearchResultsPage", () => {
  loads.search++;
  return { default: () => { renders.search++; return <p>Search</p>; } };
});
vi.mock("../../features/discover/components/DiscoverSection", async () => {
  loads.discover++;
  await gate.pending;
  return { default: () => { renders.discover++; return <p>Discover</p>; } };
});
vi.mock("../../features/discover/components/MarketSection", () => ({
  default: () => { renders.market++; return <p>Market</p>; },
}));

describe("secondary feature page composition", () => {
  it("preserves the five slots and loads deferred pages only when rendered, with recovery for a failed chunk", async () => {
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
    const childProps = (slot: unknown) => {
      if (!isValidElement<{ children: ReactElement }>(slot)) throw new Error("missing deferred slot");
      return slot.props.children.props;
    };
    expect(childProps(slots.notifications)).toMatchObject({ globalSearch: "" });
    expect(childProps(slots.discover)).toMatchObject({ globalSearch: "", interpretation: { accountId: 1, initialTarget: "en" } });
    const discover = createSecondaryPageSlots({ ...props, tab: "discover" });
    expect(childProps(discover.discover)).toMatchObject({ globalSearch: "mobile", scopedHeaderSearch: true });
    const desktop = createSecondaryPageSlots({ ...props, searchState: { ...props.searchState, phoneSearchLayout: false } });
    expect(childProps(desktop.notifications)).toMatchObject({ globalSearch: "desktop" });
    expect(renderToStaticMarkup(<>{slots.contacts}</>)).toContain("Contacts");
    expect(renders).toEqual({ notifications: 0, contacts: 1, search: 0, discover: 0, market: 0 });
    expect(loads).toEqual({ notifications: 0, discover: 0, search: 0 });

    const host = document.createElement("div");
    const root = createRoot(host);
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
    vi.spyOn(console, "error").mockImplementation(() => undefined);
    try {
      await act(async () => root.render(<>{slots.discover}</>));
      expect(host.querySelector("[role=status]")).not.toBeNull();
      expect(renders.discover).toBe(0);
      await act(async () => { gate.release(); await vi.dynamicImportSettled(); });
      expect(host.textContent).toContain("Discover");
      expect(loads).toEqual({ notifications: 0, discover: 1, search: 0 });
      await act(async () => { root.render(<>{slots.search}</>); await vi.dynamicImportSettled(); });
      await act(async () => { await vi.dynamicImportSettled(); });
      expect(host.textContent).toContain("Search");
      expect(loads.search).toBe(1);
      await act(async () => { root.render(<>{slots.notifications}</>); await vi.dynamicImportSettled(); });
      await act(async () => { await vi.dynamicImportSettled(); });
      expect(host.querySelector("[role=alert]")).not.toBeNull();
      expect(host.textContent).not.toContain("simulated chunk failure");
      expect(host.querySelectorAll("button")).toHaveLength(2);
      expect(loads.notifications).toBe(1);
      await act(async () => root.render(<>{slots.search}</>));
      expect(host.textContent).toContain("Search");
      expect(host.querySelector("[role=alert]")).toBeNull();
      expect(loads.search).toBe(1);
    } finally {
      await act(async () => root.unmount());
      vi.restoreAllMocks();
      vi.unstubAllGlobals();
    }
  });
});