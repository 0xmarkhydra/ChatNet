// @vitest-environment jsdom
import { act } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import type { Conversation } from "../types";
import { useConversationData } from "./useConversationData";
import { useConversationCategories } from "./useConversationCategories";
import { useChatInboxRuntime } from "./useChatInboxRuntime";

vi.mock("./useConversationData", () => ({ useConversationData: vi.fn() }));
vi.mock("./useConversationCategories", () => ({ useConversationCategories: vi.fn() }));

it("merges category projections without resurrecting revoked rooms and keeps the inbox order", () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const root = createRoot(document.createElement("div"));
  const first = { id: 1, name: "First" } as Conversation;
  const second = { id: 2, name: "Second" } as Conversation;
  const fresh = { ...first, name: "Updated" };
  const newRoom = { id: 4, name: "New" } as Conversation;
  let items = [first, second];
  const revokedConversationIds = { current: new Set([3]) };
  const membershipSnapshot = { current: null as Set<number> | null };
  const setConversations = vi.fn((update: (current: Conversation[]) => Conversation[]) => { items = update(items); });
  vi.mocked(useConversationData).mockReturnValue({ setConversations, revokedConversationIds, membershipSnapshot } as unknown as ReturnType<typeof useConversationData>);
  vi.mocked(useConversationCategories).mockReturnValue({} as ReturnType<typeof useConversationCategories>);
  const options = { session: null, sessionRef: { current: null }, apiFetch: vi.fn(), setStatus: vi.fn(), setNotice: vi.fn(), activeConversationIdRef: { current: null }, setMessageDrafts: vi.fn(), purgeConversation: vi.fn() };
  function Probe() { useChatInboxRuntime(options); return null; }
  try {
    act(() => root.render(<Probe />));
    const callbacks = vi.mocked(useConversationCategories).mock.calls[0][0];
    callbacks.mergeConversations([fresh, { id: 3, name: "Revoked" } as Conversation, newRoom]);
    expect(items).toEqual([fresh, second, newRoom]);
    membershipSnapshot.current = new Set([1, 2, 4]);
    callbacks.mergeConversations([{ id: 5, name: "Stale non-member" } as Conversation]);
    expect(items).toEqual([fresh, second, newRoom]);
    callbacks.setCategory(2, 9);
    expect(items[1].categoryId).toBe(9);
    callbacks.clearCategory(9);
    expect(items[1].categoryId).toBeUndefined();
  } finally { act(() => root.unmount()); vi.clearAllMocks(); vi.unstubAllGlobals(); }
});