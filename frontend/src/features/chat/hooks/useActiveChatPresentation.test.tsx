// @vitest-environment jsdom
import { act, Profiler } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import { useActiveChatPresentation } from "./useActiveChatPresentation";
import type { Conversation, Message, MessageReaction } from "../types";
import type { GroupActivity } from "../types/groupActivities";

it("does not rebuild pinned projections during unrelated render updates", () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const root = createRoot(document.createElement("div"));
  const conversation = { id: 5, type: "group" } as Conversation;
  const messages = Array.from({ length: 200 }, (_, i) => ({ id: i + 1, conversationId: 5 } as Message));
  const pinnedMessages = messages.map((message, i) => ({ message, pinnedAt: new Date(Date.UTC(2026, 11, 1, 0, i)).toISOString() }));
  const options: Parameters<typeof useActiveChatPresentation>[0] = {
    activeConversation: conversation, activeConversationId: 5, selectedChannelId: 0, userId: 1,
    pinnedMessages, activities: [], events: [], groupActivityViewedId: null, messages, reactionPreviews: {},
  };
  let result!: ReturnType<typeof useActiveChatPresentation>;
  const commits = vi.fn();
  function Probe({ tick, channel }: { tick: number; channel: number }) {
    result = useActiveChatPresentation({ ...options, selectedChannelId: channel });
    return <span>{tick}</span>;
  }
  const render = (tick: number, channel = 0) => act(() => root.render(
    <Profiler id="active-chat" onRender={commits}><Probe tick={tick} channel={channel} /></Profiler>
  ));
  try {
    render(0);
    const first = result.pinnedItems;
    expect(first).toHaveLength(200);
    expect(first[0]).toMatchObject({ message: { id: 200 } });
    for (let i = 1; i <= 20; i++) {
      render(i);
      expect(result.pinnedItems).toBe(first);
    }
    expect(commits).toHaveBeenCalledTimes(21);
    render(21, 9);
    expect(result.pinnedItems).toEqual([]);
  } finally { act(() => root.unmount()); vi.unstubAllGlobals(); }
});

it("isolates channel messages and pins, suppresses deleted reactions and derives direct peer", () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const root = createRoot(document.createElement("div"));
  const main = { id: 1, conversationId: 5, text: "main" } as Message;
  const deleted = { id: 2, conversationId: 5, channelId: 9, deleted: true } as Message;
  const other = { id: 3, conversationId: 6, channelId: 9 } as Message;
  const channel = { id: 4, conversationId: 5, channelId: 9 } as Message;
  const activity = { id: 8, pinnedAt: "2026-12-09T10:00:00Z" } as GroupActivity;
  const preview = [{ emoji: "👍", count: 1 }] as MessageReaction[];
  const group = { id: 5, type: "group" } as Conversation;
  let result!: ReturnType<typeof useActiveChatPresentation>;
  function Probe({ selectedChannelId, activeConversation }: { selectedChannelId: number; activeConversation: Conversation }) {
    result = useActiveChatPresentation({
      activeConversation, activeConversationId: activeConversation.id, selectedChannelId, userId: 1,
      pinnedMessages: [{ message: main, pinnedAt: "2026-12-09T09:00:00Z" }, { message: channel, pinnedAt: "2026-12-09T11:00:00Z" }],
      activities: [activity], events: [], groupActivityViewedId: 8,
      messages: [main, deleted, other, channel], reactionPreviews: { 2: preview, 4: preview },
    });
    return null;
  }
  try {
    act(() => root.render(<Probe selectedChannelId={0} activeConversation={group} />));
    expect(result.visibleMessages).toEqual([main]);
    expect(result.pinnedItems.map(item => item.type)).toEqual(["activity", "message"]);
    expect(result.viewedGroupActivity).toBe(activity);
    act(() => root.render(<Probe selectedChannelId={9} activeConversation={group} />));
    expect(result.visibleMessages).toEqual([{ ...deleted, reactions: [] }, { ...channel, reactions: preview }]);
    expect(result.pinnedItems.map(item => item.type)).toEqual(["message"]);
    expect(result.chatFriend).toBeNull();
    const direct = { id: 6, type: "direct", otherUserId: 2, otherUsername: "peer", name: "Peer", blockedByMe: true } as Conversation;
    act(() => root.render(<Probe selectedChannelId={9} activeConversation={direct} />));
    expect(result.conversationBlocked).toBe(true);
    expect(result.chatFriend).toMatchObject({ id: 2, username: "peer", displayName: "Peer" });
  } finally { act(() => root.unmount()); vi.unstubAllGlobals(); }
});

it("does not rescan room membership or replace visible rows for reactions in another channel", () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const root = createRoot(document.createElement("div"));
  const scan = vi.fn(() => 5);
  const messages = Array.from({ length: 200 }, (_, i) => ({
    id: i + 1, get conversationId() { return scan(); }, channelId: 0,
  } as Message));
  const options: Parameters<typeof useActiveChatPresentation>[0] = {
    activeConversation: { id: 5, type: "group" } as Conversation,
    activeConversationId: 5, selectedChannelId: 0, userId: 1,
    pinnedMessages: [], activities: [], events: [], groupActivityViewedId: null,
    messages, reactionPreviews: {},
  };
  let result!: ReturnType<typeof useActiveChatPresentation>;
  function Probe({ previews, channel = 0 }: { previews: typeof options.reactionPreviews; channel?: number }) {
    result = useActiveChatPresentation({ ...options, selectedChannelId: channel, reactionPreviews: previews });
    return null;
  }
  const preview = [{ emoji: "👍", count: 1 }] as MessageReaction[];
  const render = (previews: typeof options.reactionPreviews, channel = 0) => act(() => root.render(<Probe previews={previews} channel={channel} />));
  try {
    render({});
    const base = result.visibleMessages;
    const initialScans = scan.mock.calls.length;
    for (let i = 1; i <= 20; i++) render({ [1000 + i]: preview });
    expect(scan.mock.calls.length - initialScans).toBe(0);
    expect(result.visibleMessages).toBe(base);
    render({ 1: preview });
    expect(result.visibleMessages[0].reactions).toBe(preview);
    expect(result.visibleMessages[1]).toBe(messages[1]);
    render({});
    expect(result.visibleMessages).toBe(base);
    render({}, 9);
    expect(result.visibleMessages).toEqual([]);
  } finally { act(() => root.unmount()); vi.unstubAllGlobals(); }
});
