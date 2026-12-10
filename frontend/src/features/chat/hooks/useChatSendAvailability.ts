import { useMemo } from "react";

/** A blocked, busy or missing conversation cannot send text, attachments or quick reactions. */
export function useChatSendAvailability({ activeConversationId, conversationBlocked, mediaUploading, messageSending, messageText, messageAttachments }: {
  activeConversationId: number | null;
  conversationBlocked: boolean;
  mediaUploading: "chat" | "feed" | "story" | "profile" | null;
  messageSending: boolean;
  messageText: string;
  messageAttachments: readonly unknown[];
}) {
  const canSendSticker = Boolean(activeConversationId && !conversationBlocked && !mediaUploading && !messageSending);
  const canSend = useMemo(
    () =>
      Boolean(
        activeConversationId &&
        !conversationBlocked &&
        !mediaUploading &&
        !messageSending &&
        (messageText.trim() || messageAttachments.length > 0),
      ),
    [
      activeConversationId,
      conversationBlocked,
      messageText,
      messageAttachments.length,
      mediaUploading,
      messageSending,
    ],
  );
  return { canSend, canSendSticker, canSendLike: canSendSticker };
}
