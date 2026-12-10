// @vitest-environment jsdom
import { act } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import { useMobileHeaderSearch } from "./useMobileHeaderSearch";

it("scopes both queries by room and visit, rejects stale setters, and preserves desktop search", () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const root = createRoot(document.createElement("div"));
  const setDesktopChatListQuery = vi.fn();
  const initial: Parameters<typeof useMobileHeaderSearch>[0] = {
    sessionId: "A", routeLocation: { pathname: "/chat", search: "" }, tab: "chat",
    phoneSearchLayout: true, desktopSection: null, activeConversationId: 5, selectedChannelId: 0,
    feedFilter: "all", feedCommunitiesOpen: false, chatListFilter: "all", profileTimelineOpen: false,
    mobileSettingsView: null, translationSettingsConversationId: null,
    desktopChatListQuery: "desktop", setDesktopChatListQuery, activePostId: null, globalSearch: "global",
  };
  let result!: ReturnType<typeof useMobileHeaderSearch>;
  function Probe({ props }: { props: typeof initial }) { result = useMobileHeaderSearch(props); return null; }
  const render = (props: Partial<typeof initial>) => act(() => root.render(<Probe props={{ ...initial, ...props }} />));
  try {
    render({});
    const stale = result.setMobileQuery;
    act(() => { result.setChatListQuery("group"); result.setMobileChannelQuery("topic"); });
    expect(result.chatListQuery).toBe("group");
    expect(result.mobileChannelQuery).toBe("topic");
    render({ activeConversationId: 6 });
    expect(result.mobileQuery).toBe("");
    expect(result.mobileChannelQuery).toBe("");
    render({});
    act(() => stale("late"));
    expect(result.mobileQuery).toBe("");
    render({ tab: "feed", routeLocation: { pathname: "/feed", search: "" } });
    act(() => result.setMobileQuery("travel"));
    expect(result.feedQuery).toBe("travel");
    render({ phoneSearchLayout: false });
    expect(result.chatListQuery).toBe("desktop");
    expect(result.feedQuery).toBe("global");
    expect(result.mobileHeaderSearch).toBeUndefined();
    act(() => result.setChatListQuery("new"));
    expect(setDesktopChatListQuery).toHaveBeenCalledWith("new");
  } finally { act(() => root.unmount()); vi.unstubAllGlobals(); }
});
