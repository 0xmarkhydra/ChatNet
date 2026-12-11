import type { Conversation } from "../types";
import { hasConversationMembership } from "./conversationMembershipLifecycle";

type NamedContact = { nickname?: string };
type ContactMetadataByUserId = Readonly<Record<number, NamedContact | undefined>>;

export function withContactNicknames(
  conversations: readonly Conversation[],
  metadata: ContactMetadataByUserId,
): Conversation[] {
  return conversations.map((conversation) => ({
    ...conversation,
    name: conversation.type === "direct" && conversation.otherUserId
      ? metadata[conversation.otherUserId]?.nickname || conversation.name
      : conversation.name,
  }));
}

function normalizeChatName(value: string): string {
  return value.toLocaleLowerCase("vi-VN").normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "").replace(/đ/g, "d");
}

export type ChatListFilter = "all" | "unread" | "groups";

export function selectChatListConversations(args: {
  visibleConversations: readonly Conversation[];
  searchActive: boolean;
  searchItems: readonly Conversation[];
  searchQuery: string;
  filter: ChatListFilter;
  revokedIds: ReadonlySet<number>;
  membershipIds?: ReadonlySet<number> | null;
  contactMetadata: ContactMetadataByUserId;
}): Conversation[] {
  const { visibleConversations, searchActive, searchItems, searchQuery, filter, revokedIds, membershipIds = null, contactMetadata } = args;
  const allowed = (conversation: Conversation) => hasConversationMembership(conversation.id, revokedIds, membershipIds);
  if (searchActive) {
    const keyword = normalizeChatName(searchQuery.trim());
    return withContactNicknames(
      searchItems.filter(allowed),
      contactMetadata,
    ).filter((conversation) => normalizeChatName(conversation.name).includes(keyword));
  }
  return visibleConversations.filter((conversation) => {
    if (!allowed(conversation)) return false;
    if (filter === "unread" && conversation.unreadCount <= 0 && !conversation.manualUnread) return false;
    if (filter === "groups" && conversation.type !== "group") return false;
    return true;
  });
}

export function sortChatListConversations(conversations: readonly Conversation[]): Conversation[] {
  return [...conversations].sort((a, b) =>
    Number(Boolean(b.pinnedAt)) - Number(Boolean(a.pinnedAt)) ||
    (b.pinnedAt || "").localeCompare(a.pinnedAt || "") ||
    (b.lastMessageAt || b.createdAt).localeCompare(a.lastMessageAt || a.createdAt),
  );
}

export function selectConversationRail({ displayConversations, category, revokedIds, membershipIds, search, query, filter, contactMetadata }: {
  displayConversations: Conversation[];
  category: { selected: number | null; items: Conversation[] };
  revokedIds: ReadonlySet<number>;
  membershipIds: ReadonlySet<number> | null;
  search: { active: boolean; items: Conversation[] };
  query: string; filter: ChatListFilter; contactMetadata: ContactMetadataByUserId;
}) {
  // Category data may be stale after membership revocation. Never restore a revoked room.
  const visibleConversations = (category.selected === null ? displayConversations
    : category.items.map(item => displayConversations.find(c => c.id === item.id) || item))
    .filter(item => hasConversationMembership(item.id, revokedIds, membershipIds));
  const chatListConversations = selectChatListConversations({
    visibleConversations, searchActive: search.active, searchItems: search.items,
    searchQuery: query, filter, revokedIds, membershipIds, contactMetadata,
  });
  return { visibleConversations, chatListConversations, sortedChatListConversations: sortChatListConversations(chatListConversations) };
}