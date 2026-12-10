import { expect, it, vi } from "vitest";
import { createMobileSearchPresentation } from "./createMobileSearchPresentation";

function setup() {
  const setMobileQuery = vi.fn();
  const setMobileChannelQuery = vi.fn();
  const prepareSearch = vi.fn();
  const options: Parameters<typeof createMobileSearchPresentation>[0] = {
    search: {
      mobileChatSurface: "channels",
      mobileHeaderSearch: { scope: "visit", query: "room", onQuery: setMobileQuery },
      mobileChannelQuery: "topic", mobileQuery: "room", setMobileQuery, setMobileChannelQuery,
      mobileChatHeaderActionsRef: { current: { prepareSearch, toggleRail: vi.fn() } },
    },
    phoneSearchLayout: true, tab: "chat", desktopSection: null, translationSettingsConversationId: null,
    activeConversation: { type: "group", hasTopics: true }, pathname: "/chat", feedRoutePostId: 0,
  };
  return { options, setMobileQuery, setMobileChannelQuery, prepareSearch };
}

it("selects the channel or conversation search and clears both on close", () => {
  const { options, setMobileQuery, setMobileChannelQuery, prepareSearch } = setup();
  const channel = createMobileSearchPresentation(options);
  expect(channel.mobile).toMatchObject({ scope: "visit", query: "topic", target: "channels" });
  channel.mobile?.onQuery("new");
  expect(setMobileChannelQuery).toHaveBeenCalledWith("new");
  channel.onMobileOpen?.();
  expect(prepareSearch).toHaveBeenCalledOnce();
  channel.mobile?.onClose?.();
  expect(setMobileQuery).toHaveBeenCalledWith("");
  expect(setMobileChannelQuery).toHaveBeenCalledWith("");
  const rail = createMobileSearchPresentation({ ...options, search: { ...options.search, mobileChatSurface: "conversations" } });
  expect(rail.mobile).toMatchObject({ query: "room", target: "conversations" });
  expect(createMobileSearchPresentation({ ...options, activeConversation: { type: "direct" } }).mobile?.target).toBe("conversations");
});

it("suppresses mobile search for translation and feed detail, without changing desktop search", () => {
  const { options } = setup();
  expect(createMobileSearchPresentation({ ...options, translationSettingsConversationId: 7 }).mobile).toBeNull();
  expect(createMobileSearchPresentation({ ...options, tab: "profile", pathname: "/settings/translation" }).mobile).toBeNull();
  expect(createMobileSearchPresentation({ ...options, tab: "feed", feedRoutePostId: 42 }).mobile).toBeNull();
  expect(createMobileSearchPresentation({ ...options, phoneSearchLayout: false, search: { ...options.search, mobileHeaderSearch: undefined } }).mobile).toBeUndefined();
});
