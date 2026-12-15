import type { useConversationData } from "../hooks/useConversationData";
import type { useMessageData } from "../hooks/useMessageData";
import { resetConversationMembershipOnLogout } from "./conversationMembershipLifecycle";

type InboxReset = Pick<ReturnType<typeof useConversationData>, "setConversations" | "revokedConversationIds" | "membershipSnapshot" | "membershipSyncSequence" | "membershipEventSequence" | "setHasMoreConversations" | "setConversationLoadingMore" | "conversationOffset" | "conversationPagingBusy">;
type HistoryReset = Pick<ReturnType<typeof useMessageData>, "setMessages" | "setHasMoreMessages" | "setMessagesLoadingMore" | "messagesPagingBusy">;

/** Session teardown clears data and invalidates the old membership projection. */
export function resetChatInboxOnLogout(inbox: InboxReset) {
  inbox.setConversations([]);
  resetConversationMembershipOnLogout(inbox);
  inbox.setHasMoreConversations(false);
  inbox.setConversationLoadingMore(false);
  inbox.conversationOffset.current = 0;
  inbox.conversationPagingBusy.current = false;
}

export function resetChatHistoryOnLogout(history: HistoryReset) {
  history.setMessages([]);
  history.setHasMoreMessages(false);
  history.setMessagesLoadingMore(false);
  history.messagesPagingBusy.current = false;
}
