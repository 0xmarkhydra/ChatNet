// @vitest-environment jsdom
import { act } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import ChatActionDialogs from "./ChatActionDialogs";

vi.mock("./ConversationActionDialog", () => ({ default: () => <div data-testid="conversation-dialog" /> }));
vi.mock("./MessageActionDialog", () => ({ default: () => <div data-testid="message-dialog" /> }));
vi.mock("./GroupActivities", () => ({ GroupActivityDialog: () => <div data-testid="group-dialog" /> }));

type Options = Parameters<typeof ChatActionDialogs>[0];
it("suppresses stale dialog targets after membership or channel changes", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const host = document.createElement("div");
  const root = createRoot(host);
  const group = { id: 7, type: "group" };
  const options = {
    panel: { activeConversationId: 7, selectedChannelId: 2, conversationActionId: 7, messageActionId: 31, groupActivityCreateKind: "poll", groupActivityViewedId: null },
    room: { messages: [{ id: 31, conversationId: 7, channelId: 2 }], conversationListSearch: { items: [group] } },
    inbox: { conversationCategories: { items: [group] } },
    commands: {}, mutations: {}, activities: {}, presentation: { viewedGroupActivity: null },
    activeConversation: group, displayConversations: [], revokedIds: new Set<number>(), membershipIds: new Set([7]),
  } as unknown as Options;
  const render = (o: Options) => act(async () => root.render(<ChatActionDialogs {...o} />));
  const visible = (id: string) => Boolean(host.querySelector('[data-testid="' + id + '"]'));
  try {
    await render(options);
    expect(visible("conversation-dialog")).toBe(true);
    expect(visible("message-dialog")).toBe(true);
    expect(visible("group-dialog")).toBe(true);
    await render({ ...options, panel: { ...options.panel, selectedChannelId: 3 } });
    expect(visible("message-dialog")).toBe(false);
    expect(visible("group-dialog")).toBe(true);
    await render({ ...options, panel: { ...options.panel, activeConversationId: 8 }, membershipIds: new Set([7, 8]) });
    expect(visible("message-dialog")).toBe(false);
    expect(visible("group-dialog")).toBe(false);
    await render({ ...options, membershipIds: new Set() });
    expect(host.childElementCount).toBe(0);
    await render({ ...options, revokedIds: new Set([7]) });
    expect(host.childElementCount).toBe(0);
  } finally {
    await act(async () => root.unmount());
    vi.unstubAllGlobals();
  }
});
