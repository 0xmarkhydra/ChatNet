// @vitest-environment jsdom
import { act } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import type { FriendConnection } from "../types";
import type { Conversation } from "../../chat";
import { useContactDirectory } from "./useContactDirectory";

vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);

const friends: FriendConnection[] = [
  { id: 1, username: "an", displayName: "An", online: true, updatedAt: "", status: "accepted" },
  { id: 2, username: "binh", displayName: "Bình", online: false, updatedAt: "", status: "accepted" },
];
const metadata = { 1: { nickname: "Bạn An", note: "", favorite: true } };

it("retains the directory results when unrelated search text changes outside the calls view", () => {
  const host = document.createElement("div");
  document.body.append(host);
  const root = createRoot(host);
  const snapshots: unknown[] = [];
  function Probe({ query, embedded }: { query: string; embedded: boolean }) {
    const directory = useContactDirectory({
      friends, contactMetadata: metadata, embeddedInCalls: embedded,
      friendQuery: query, directoryFilter: "alphabetical", callConversations: [],
    });
    snapshots.push(directory.visibleFriends);
    return <span>{directory.visibleFriends.map(item => item.username).join(",")}</span>;
  }
  try {
    act(() => root.render(<Probe query="a" embedded={false} />));
    act(() => root.render(<Probe query="different" embedded={false} />));
    expect(snapshots[1]).toBe(snapshots[0]);
    expect(host.textContent).toBe("an,binh");
    act(() => root.render(<Probe query="binh" embedded={true} />));
    expect(host.textContent).toBe("binh");
  } finally {
    act(() => root.unmount());
    host.remove();
  }
});

it("does not build friend lookup sets when the calls directory is empty", () => {
  const input = [friends[1], friends[0]];
  const lookup = vi.spyOn(input, "map");
  const host = document.createElement("div");
  const root = createRoot(host);
  const empty: Conversation[] = [];
  let latest: ReturnType<typeof useContactDirectory> | undefined;
  function Probe() {
    latest = useContactDirectory({
      friends: input, contactMetadata: metadata, embeddedInCalls: false,
      friendQuery: "", directoryFilter: "alphabetical", callConversations: empty,
    });
    return null;
  }
  try {
    act(() => root.render(<Probe />));
    expect(latest?.visibleFriends.map(item => item.id)).toEqual([1, 2]);
    expect(latest?.callSections).toEqual({ groups: [], otherContacts: [] });
    expect(input[0].id).toBe(2);
    expect(input[1].id).toBe(1);
    expect(lookup).not.toHaveBeenCalled();
  } finally {
    act(() => root.unmount());
    lookup.mockRestore();
  }
});

const conversation = (id: number, type: Conversation["type"], name: string, otherUsername?: string, otherUserId?: number): Conversation => ({
  id, type, name, otherUsername, otherUserId, memberCount: 2, unreadCount: 0,
  online: false, lastMessage: "", createdAt: "2026-01-01T00:00:00Z",
});

it("keeps group and direct conversation order, excludes matching friends, and filters calls", () => {
  const calls = [
    conversation(10, "direct", "Already a friend by username", "AN", 99),
    conversation(11, "group", "An group"),
    conversation(12, "direct", "Other contact", "outside", 99),
    conversation(13, "direct", "Already a friend by ID", "renamed", 2),
    conversation(14, "group", "Bình group"),
    conversation(15, "direct", "Bình outside", "different", 100),
  ];
  const host = document.createElement("div");
  const root = createRoot(host);
  let latest: ReturnType<typeof useContactDirectory> | undefined;
  function Probe({ query }: { query: string }) {
    latest = useContactDirectory({
      friends, contactMetadata: metadata, embeddedInCalls: true,
      friendQuery: query, directoryFilter: "alphabetical", callConversations: calls,
    });
    return null;
  }
  try {
    act(() => root.render(<Probe query="" />));
    expect(latest?.callSections.groups.map(item => item.id)).toEqual([11, 14]);
    expect(latest?.callSections.otherContacts.map(item => item.id)).toEqual([12, 15]);
    act(() => root.render(<Probe query="BÌNH" />));
    expect(latest?.visibleFriends.map(item => item.id)).toEqual([2]);
    expect(latest?.callSections.groups.map(item => item.id)).toEqual([14]);
    expect(latest?.callSections.otherContacts.map(item => item.id)).toEqual([15]);
    expect(calls.map(item => item.id)).toEqual([10, 11, 12, 13, 14, 15]);
  } finally {
    act(() => root.unmount());
  }
});
