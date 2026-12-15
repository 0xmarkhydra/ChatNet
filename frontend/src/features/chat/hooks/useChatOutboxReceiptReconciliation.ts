import { useEffect, type RefObject } from "react";
import { useLatest } from "../../../shared/hooks/useLatest";
import type { Message } from "../types";
import { confirmChatMessage, type QueuedChatMessage } from "../lib/chatOutbox";

/**
 * Reconcile locally queued sends against messages confirmed by the server.
 * Never drop another account's receipts or messages without a clientId.
 */
export function useChatOutboxReceiptReconciliation({
  messages,
  sessionId,
  userId,
  chatOutboxRef,
  updateChatOutbox,
}: {
  messages: readonly Message[];
  sessionId: string | null;
  userId: number | null;
  chatOutboxRef: RefObject<QueuedChatMessage[]>;
  updateChatOutbox: (transform: (items: QueuedChatMessage[]) => QueuedChatMessage[]) => QueuedChatMessage[];
}) {
  const updateRef = useLatest(updateChatOutbox);

  useEffect(() => {
    if (!sessionId || !userId || !messages.length || !chatOutboxRef.current.length) return;
    const delivered = messages.filter(message => message.senderId === userId && Boolean(message.clientId));
    if (!delivered.length) return;
    updateRef.current(items => delivered.reduce((pending, message) =>
      confirmChatMessage(pending, message.clientId!, message.conversationId, message.replyToStoryId, message.deleted), items));
  }, [messages, sessionId, userId, chatOutboxRef, updateRef]);
}
