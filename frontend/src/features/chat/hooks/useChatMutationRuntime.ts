import { useChatSendAvailability } from "./useChatSendAvailability";
import { useSession } from "../../../shared/context/SessionContext";
import { useChatOutboxReconnect } from "./useChatOutboxReconnect";
import { useChatOutboxReceiptReconciliation } from "./useChatOutboxReceiptReconciliation";
import type { Message } from "../types";
import { useOutboxDelivery, type UseOutboxDeliveryDeps } from "./useOutboxDelivery";
import { useMessageSender, type UseMessageSenderDeps } from "./useMessageSender";
import { useMessageEdits, type UseMessageEditsDeps } from "./useMessageEdits";
import { useMessageReactions, type UseMessageReactionsDeps } from "./useMessageReactions";

type Options = Parameters<typeof useChatSendAvailability>[0] & UseOutboxDeliveryDeps &
  Omit<UseMessageSenderDeps, "canSend" | "canSendLike" | "canSendSticker" | "retryQueuedChatMessages"> &
  UseMessageEditsDeps & UseMessageReactionsDeps & { messages: readonly Message[] };

/** A single message mutation surface retains the shared draft, outbox and receipt owners. */
export function useChatMutationRuntime(options: Options) {
  const availability = useChatSendAvailability(options);
  const delivery = useOutboxDelivery(options);
  const sender = useMessageSender({ ...options, ...availability, ...delivery });
  const edits = useMessageEdits(options);
  const reactions = useMessageReactions(options);
  const { session } = useSession();
  useChatOutboxReconnect({
    sessionId: session.sessionId,
    retryQueuedMessages: delivery.retryQueuedChatMessages,
    setChatOnline: options.setChatOnline,
  });
  useChatOutboxReceiptReconciliation({
    sessionId: session.sessionId,
    userId: session.user.id,
    messages: options.messages,
    chatOutboxRef: options.chatOutboxRef,
    updateChatOutbox: options.updateChatOutbox,
  });
  return { ...availability, ...delivery, ...sender, ...edits, ...reactions };
}
