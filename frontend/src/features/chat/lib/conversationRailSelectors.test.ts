import { expect, it } from "vitest";
import { selectConversationRail } from "./conversationRailSelectors";
import type { Conversation } from "../types";

const conversation = (id: number, name: string, extra: Partial<Conversation> = {}): Conversation => ({
  id, name, type: "direct", memberCount: 2, otherUserId: id, unreadCount: 0, lastMessage: "",
  online: false, createdAt: "2026-12-01", ...extra,
});

it("keeps current category members, prefers fresh conversation records, and sorts pinned rooms first", () => {
  const fresh = conversation(1, "Fresh", { pinnedAt: "2026-12-08" });
  const stale = conversation(1, "Stale");
  const revoked = conversation(2, "Revoked");
  const missingMembership = conversation(3, "Missing");
  const older = conversation(4, "Older");
  const result = selectConversationRail({
    displayConversations: [fresh], category: { selected: 9, items: [older, stale, revoked, missingMembership] },
    revokedIds: new Set([2]), membershipIds: new Set([1, 2, 4]),
    search: { active: false, items: [] }, query: "", filter: "all", contactMetadata: {},
  });
  expect(result.visibleConversations).toEqual([older, fresh]);
  expect(result.sortedChatListConversations).toEqual([fresh, older]);
});

it("keeps search separate from the active category projection", () => {
  const visible = conversation(1, "Current");
  const result = selectConversationRail({
    displayConversations: [visible], category: { selected: 9, items: [visible] },
    revokedIds: new Set([3]), membershipIds: new Set([1, 2, 3]),
    search: { active: true, items: [conversation(2, "Đức"), conversation(3, "Đức"), conversation(4, "Đức")] },
    query: "duc", filter: "all", contactMetadata: {},
  });
  expect(result.visibleConversations).toEqual([visible]);
  expect(result.chatListConversations.map(item => item.id)).toEqual([2]);
});

it("excludes stale revoked and non-member rows even in the all-inbox view", () => {
  const rows = [conversation(1, "Current"), conversation(2, "Revoked"), conversation(3, "Missing")];
  const base = { displayConversations: rows, category: { selected: null, items: [] }, revokedIds: new Set([2]), search: { active: false, items: [] }, query: "", filter: "all" as const, contactMetadata: {} };
  expect(selectConversationRail({ ...base, membershipIds: new Set([1, 2]) }).visibleConversations.map(c => c.id)).toEqual([1]);
  expect(selectConversationRail({ ...base, membershipIds: null }).visibleConversations.map(c => c.id)).toEqual([1, 3]);
  expect(selectConversationRail({ ...base, membershipIds: new Set<number>() }).visibleConversations).toEqual([]);
});