import { useChatSendAvailability } from "./useChatSendAvailability";
import { useOutboxDelivery, type UseOutboxDeliveryDeps } from "./useOutboxDelivery";
import { useMessageSender, type UseMessageSenderDeps } from "./useMessageSender";
import { useMessageEdits, type UseMessageEditsDeps } from "./useMessageEdits";
import { useMessageReactions, type UseMessageReactionsDeps } from "./useMessageReactions";

type Options = Parameters<typeof useChatSendAvailability>[0] & UseOutboxDeliveryDeps &
  Omit<UseMessageSenderDeps, "canSend" | "canSendLike" | "canSendSticker" | "retryQueuedChatMessages"> &
  UseMessageEditsDeps & UseMessageReactionsDeps;

/** A single message mutation surface retains the shared draft, outbox and receipt owners. */
export function useChatMutationRuntime(options: Options) {
  const availability = useChatSendAvailability(options);
  const delivery = useOutboxDelivery(options);
  const sender = useMessageSender({ ...options, ...availability, ...delivery });
  const edits = useMessageEdits(options);
  const reactions = useMessageReactions(options);
  return { ...availability, ...delivery, ...sender, ...edits, ...reactions };
}
