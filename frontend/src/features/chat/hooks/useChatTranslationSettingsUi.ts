import { useState } from "react";
import { useScopedState } from "../../../shared/hooks/useScopedState";

/** A translation-settings visit belongs to the active conversation and user. */
export function useChatTranslationSettingsUi(userId: number, activeConversationId: number | null) {
  const scope = JSON.stringify([userId, activeConversationId]);
  const [translationSettingsConversationId, setTranslationSettingsConversationId] = useScopedState<number | null>(scope, null);
  // Keep the existing search preference until the caller explicitly clears it.
  const [translationSettingsSearch, setTranslationSettingsSearch] = useState("");
  return { translationSettingsConversationId, setTranslationSettingsConversationId, translationSettingsSearch, setTranslationSettingsSearch };
}
