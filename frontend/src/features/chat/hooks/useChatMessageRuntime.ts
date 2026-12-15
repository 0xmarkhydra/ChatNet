import { useCallback, useRef, useState } from "react";
import type { Message, MessageDraft, MessageReaction } from "../types";
import type { MessageCopyTarget } from "../utils/messageCopyTarget";

/** Session-lifetime message state shared by delivery, realtime and the chat UI.
 * Conversation/channel draft and history state remain in their existing owners.
 */
export function useChatMessageRuntime() {
  const messagesScrollRef = useRef<HTMLDivElement>(null);
  const messageScrollAtBottom = useRef(true);
  const setMessageScrollAtBottom = useCallback((next: boolean) => { messageScrollAtBottom.current = next; }, []);
  const ownSendScrollConversation = useRef<number | null>(null);
  const [messageCopyTarget, setMessageCopyTarget] =
    useState<MessageCopyTarget | null>(null);

  const [messageSending, setMessageSending] = useState(false);
  const sendingRef = useRef(false);
  const [outgoingMessage, setOutgoingMessage] = useState<Message | null>(null);
  const [reactionPreviews, setReactionPreviews] = useState<
    Record<number, MessageReaction[]>
  >({});
  const messageChanges = useRef(new Set<number>());
  const resetMessageChanges = useCallback((next: Set<number>) => { messageChanges.current = next; }, []);
  const messageReceipts = useRef(new Map<string, Message | null>());
  // Preserve the request ID for an ambiguous send so a retry cannot create another row.
  const pendingSend = useRef<{
    sessionId: string;
    conversationId: number;
    signature: string;
    clientId: string;
    draft: MessageDraft;
  } | null>(null);
  const bottomRef = useRef<HTMLDivElement>(null);
  return {
    messagesScrollRef, messageScrollAtBottom, setMessageScrollAtBottom, ownSendScrollConversation,
    messageCopyTarget, setMessageCopyTarget, messageSending, setMessageSending, sendingRef,
    outgoingMessage, setOutgoingMessage, reactionPreviews, setReactionPreviews, messageChanges,
    resetMessageChanges, messageReceipts, pendingSend, bottomRef,
  };
}