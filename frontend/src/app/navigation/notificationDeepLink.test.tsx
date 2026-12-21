// @vitest-environment jsdom
import { act, useEffect } from "react";
import { createRoot } from "react-dom/client";
import { afterEach, describe, expect, it, vi } from "vitest";
import { HashRouter, MemoryRouter, useLocation, useNavigate } from "react-router-dom";
import { notificationDeepLink, notificationRouteTarget } from "./notificationDeepLink";
import { useAuthedDeepLinks } from "./useAuthedDeepLinks";
import DiscoverSection, { type DiscoverSectionProps } from "../../features/discover/components/DiscoverSection";

vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
const cleanup: Array<() => void> = [];

describe("notification deep links", () => {
  it("parses feed, contacts and valid conversation/message IDs", () => {
    expect(notificationDeepLink(new URLSearchParams("tab=feed&conversation=12&message=34")))
      .toEqual({ tab: "feed", conversationId: 12, messageId: 34 });
    expect(notificationDeepLink(new URLSearchParams("tab=contacts&conversation=-1&message=oops")))
      .toEqual({ tab: "contacts", conversationId: null, messageId: null });
    expect(notificationDeepLink(new URLSearchParams("conversation=0&message=1.5")))
      .toEqual({ tab: null, conversationId: null, messageId: null });
    for (const invalid of ["0x10", "1e2", "+12", " 12", "012", "1.0", "9007199254740992"]) {
      expect(notificationDeepLink(new URLSearchParams(`conversation=${encodeURIComponent(invalid)}&message=${encodeURIComponent(invalid)}`)))
        .toEqual({ tab: null, conversationId: null, messageId: null });
    }
  });

  it("routes valid conversation links to chat, keeping unrelated invite parameters and hash", () => {
    expect(notificationRouteTarget({
      pathname: "/feed", search: "?invite=someone&conversation=12&message=34&tab=feed", hash: "#room",
    })).toEqual({
      tab: "feed", conversationId: 12, messageId: 34,
      to: { pathname: "/chat/12", search: "?invite=someone", hash: "#room" },
    });
    expect(notificationRouteTarget({ pathname: "/chat", search: "?invite=someone", hash: "" })).toBeNull();
  });

  it("preserves post detail URLs when consuming legacy feed tab links", () => {
    expect(notificationRouteTarget({ pathname: "/chat", search: "?tab=feed&post=41", hash: "" })?.to)
      .toEqual({ pathname: "/", search: "?post=41", hash: "" });
    expect(notificationRouteTarget({ pathname: "/chat", search: "?conversation=-5&foo=1", hash: "" })?.to)
      .toEqual({ pathname: "/chat", search: "?foo=1", hash: "" });
  });

  it("does not consume Discover's feature-owned tabs", () => {
    for (const tab of ["all", "topics", "places", "people", "posts", "communities", "recent"]) {
      expect(notificationRouteTarget({ pathname: "/discover", search: "?tab=" + tab, hash: "" })).toBeNull();
    }
    expect(notificationRouteTarget({ pathname: "/discover", search: "?tab=people&message=invalid", hash: "" })?.to)
      .toEqual({ pathname: "/discover", search: "?tab=people", hash: "" });
    expect(notificationRouteTarget({ pathname: "/discover", search: "?tab=people&conversation=12", hash: "" })?.to)
      .toEqual({ pathname: "/chat/12", search: "", hash: "" });
    expect(notificationRouteTarget({ pathname: "/discover", search: "?tab=feed&post=41", hash: "" })?.to)
      .toEqual({ pathname: "/", search: "?post=41", hash: "" });
  });

  it("keeps all Discover shortcuts open under the global notification URL effect", async () => {
    const container = document.createElement("div");
    document.body.append(container);
    const root = createRoot(container);
    const props: DiscoverSectionProps = {
      request: vi.fn(async () => ({ ok: true, json: async () => [] }) as Response),
      sessionId: "session-a", actOnFriend: vi.fn(async () => {}),
      findNearby: vi.fn(async () => {}), friendActionBusy: null,
      friendRelationship: () => "none", globalSearch: "", nearbyBusy: false,
      nearbyRadiusKm: 5, nearbyResultRadiusKm: 5, nearbyScanning: false,
      nearbyUntil: 0, nearbyUsers: [], setGlobalSearch: vi.fn(),
      setNearbyRadiusKm: vi.fn(), stopNearby: vi.fn(async () => {}),
    };
    function Shell() {
      const location = useLocation();
      const navigate = useNavigate();
      useEffect(() => {
        const target = notificationRouteTarget(location);
        if (target) navigate(target.to, { replace: true });
      }, [location, navigate]);
      return <><DiscoverSection {...props} /><output>{location.pathname + location.search}</output></>;
    }
    try {
      await act(async () => root.render(<MemoryRouter initialEntries={["/discover"]}><Shell /></MemoryRouter>));
      for (const [tab, title] of [
        ["topics", "Chủ đề cho bạn"], ["people", "Mọi người"], ["posts", "Bài viết"],
        ["communities", "Cộng đồng"], ["recent", "Gần đây"], ["places", "Địa điểm"],
      ] as const) {
        await act(async () => container.querySelector<HTMLButtonElement>(".explore-tabs button")?.click());
        const shortcut = tab === "places"
          ? container.querySelector<HTMLButtonElement>(".explore-feature-primary")
          : [...container.querySelectorAll<HTMLButtonElement>(".explore-shortcut-grid button")].find(button => button.textContent === title);
        expect(shortcut).toBeTruthy();
        await act(async () => shortcut?.click());
        if (tab === "places" || tab === "recent") await act(async () => { await vi.dynamicImportSettled(); });
        expect(container.querySelector("output")?.textContent).toBe("/discover?tab=" + tab);
        expect(container.querySelector('.explore-tabs [aria-current="page"]')?.textContent).toBe(title);
        expect(container.querySelector(".explore-shortcuts")).toBeNull();
      }
      expect(props.findNearby).not.toHaveBeenCalled();
    } finally {
      await act(async () => root.unmount());
      container.remove();
    }
  });

  it("navigates inside Desktop HashRouter without rewriting the outer browser URL", () => {
    const previousUrl = window.location.href;
    const container = document.createElement("div");
    document.body.append(container);
    window.history.replaceState(null, "", "/#/chat?conversation=12&message=34&invite=someone");
    const root = createRoot(container);

    function Probe() {
      const location = useLocation();
      const navigate = useNavigate();
      return (
        <div>
          <output>{location.pathname + location.search}</output>
          <button onClick={() => {
            const target = notificationRouteTarget(location);
            if (target) navigate(target.to, { replace: true });
          }}>Consume</button>
        </div>
      );
    }
    act(() => root.render(<HashRouter><Probe /></HashRouter>));
    cleanup.push(() => {
      act(() => root.unmount());
      container.remove();
      window.history.replaceState(null, "", previousUrl);
    });

    act(() => container.querySelector("button")?.click());
    expect(window.location.pathname + window.location.search).toBe("/");
    expect(window.location.hash).toBe("#/chat/12?invite=someone");
    expect(container.querySelector("output")?.textContent).toBe("/chat/12?invite=someone");
  });
});

afterEach(() => {
  while (cleanup.length) cleanup.pop()!();
});
it.each([
  ["?conversation=12&message=34", { conversationId: 12, messageId: 34, revision: 1 }],
  ["?conversation=12", null],
] as const)("opens the routed conversation and owns the message jump for %s", async (query, expected) => {
  const host = document.createElement("div");
  const root = createRoot(host);
  const calls: string[] = [];
  const chat = { setChatSearchJump: vi.fn(), nextChatSearchJumpRevision: vi.fn(() => 1) };
  const openVisitor = vi.fn();
  const setDesktopSection = vi.fn(() => { calls.push("section"); });
  const setActiveConversationId = vi.fn(() => { calls.push("conversation"); });
  function Probe() {
    const location = useLocation();
    useAuthedDeepLinks({ token: "token", ownUsername: "owner", openVisitor, chat, setDesktopSection, setActiveConversationId });
    return <output>{location.pathname + location.search}</output>;
  }
  try {
    await act(async () => root.render(<MemoryRouter initialEntries={["/feed" + query]}><Probe /></MemoryRouter>));
    expect(host.textContent).toBe("/chat/12");
    expect(setDesktopSection).toHaveBeenCalledExactlyOnceWith(null);
    expect(setActiveConversationId).toHaveBeenCalledExactlyOnceWith(12);
    expect(chat.setChatSearchJump).toHaveBeenCalledExactlyOnceWith(expected);
    expect(chat.nextChatSearchJumpRevision).toHaveBeenCalledTimes(expected ? 1 : 0);
    expect(calls).toEqual(["section", "conversation"]);
  } finally { await act(async () => root.unmount()); }
});