import { hasConversationMembership } from "../lib/conversationMembershipLifecycle";
import { resetChatInboxOnLogout } from "../lib/chatLogoutReset";
import { useConversationData } from "./useConversationData";
import { useConversationCategories } from "./useConversationCategories";

/** Owns the inbox and category projections, including revoked-membership filtering. */
export function useChatInboxRuntime(options: Parameters<typeof useConversationData>[0]) {
  const inbox = useConversationData(options);
  const { session, sessionRef, apiFetch, setStatus, setNotice } = options;
  const { setConversations, revokedConversationIds, membershipSnapshot } = inbox;
  const conversationCategories = useConversationCategories({
    session,
    sessionRef,
    apiFetch,
    setStatus,
    setNotice,
    mergeConversations: (items) =>
      setConversations((current) => {
        const fresh = new Map(
          items
            .filter((c) => hasConversationMembership(c.id, revokedConversationIds.current, membershipSnapshot.current))
            .map((c) => [c.id, c]),
        );
        return [
          ...current.map((c) => fresh.get(c.id) || c),
          ...[...fresh.values()].filter(
            (c) => !current.some((p) => p.id === c.id),
          ),
        ];
      }),
    setCategory: (id, categoryId) =>
      setConversations((current) =>
        current.map((c) =>
          c.id === id ? { ...c, categoryId: categoryId || undefined } : c,
        ),
      ),
    clearCategory: (id) =>
      setConversations((current) =>
        current.map((c) =>
          c.categoryId === id ? { ...c, categoryId: undefined } : c,
        ),
      ),
  });
  return { ...inbox, conversationCategories, resetInboxOnLogout: () => resetChatInboxOnLogout(inbox) };
}