import { useState, useRef, useEffect } from "react";
import { useLatest } from "../../../shared/hooks/useLatest";
import { useScopedState } from "../../../shared/hooks/useScopedState";
import { type ConversationTranslationSettingsMap, readConversationTranslationSettings } from "../lib/conversationTranslationSettings";
import { type Session } from "../../../shared/types/session";

export type UseTranslationStateDeps = {
  session: Session | null;
  activeConversationId?: number | null;
};

export function useTranslationState({
  session,
  activeConversationId = null,
}: UseTranslationStateDeps) {
  const [translations, setTranslations] = useState<Record<number, string>>({});
  const [targetLanguage, setTargetLanguage] = useState("en");
  const translationScope = JSON.stringify([session?.sessionId ?? null, targetLanguage]);
  const [translationOriginals, setTranslationOriginals] = useScopedState<Record<number, boolean>>(translationScope, {});
  const [manuallyTranslated, setManuallyTranslated] = useScopedState<Record<number, boolean>>(translationScope, {});
  const [translationPending, setTranslationPending] = useScopedState<Record<number, boolean>>(translationScope, {});
  const [translationFailures, setTranslationFailures] = useScopedState<Record<number, boolean>>(translationScope, {});
  const translationAttempted = useRef(new Set<string>());
  const [translationMenuOpen, setTranslationMenuOpen] = useState(false);
  useEffect(() => {
    if (!translationMenuOpen) return;
    const onOutsidePointer = (event: PointerEvent) => {
      if (
        event.target instanceof Element &&
        !event.target.closest(".translation-hub, .translation-dialog-modal, .translation-hub-scrim")
      ) {
        setTranslationMenuOpen(false);
      }
    };
    const onEscape = (event: KeyboardEvent) => {
      if (event.key === "Escape") setTranslationMenuOpen(false);
    };
    document.addEventListener("pointerdown", onOutsidePointer, true);
    document.addEventListener("keydown", onEscape);
    return () => {
      document.removeEventListener("pointerdown", onOutsidePointer, true);
      document.removeEventListener("keydown", onEscape);
    };
  }, [translationMenuOpen]);
  useEffect(() => {
    translationAttempted.current.clear();
  }, [translationScope]);
  const [autoTranslate, setAutoTranslate] = useState(true);
  const userId = session?.user.id;
  const [overridesUserId, setOverridesUserId] = useState(userId);
  const [conversationTranslationOverrides, setConversationTranslationOverrides] = useState<ConversationTranslationSettingsMap>(
    () => userId ? readConversationTranslationSettings(userId) : {},
  );
  if (overridesUserId !== userId) {
    setOverridesUserId(userId);
    setConversationTranslationOverrides(userId ? readConversationTranslationSettings(userId) : {});
  }

  const activeChatTranslationSettings = activeConversationId === null
    ? undefined : conversationTranslationOverrides[activeConversationId];
  const effectiveAutoTranslate = activeChatTranslationSettings?.enabled ?? autoTranslate;
  const effectiveTargetLanguage = activeChatTranslationSettings?.targetLanguage ?? targetLanguage;
  const translationLanguageRef = useLatest(effectiveTargetLanguage);

  return {
    activeChatTranslationSettings,
    effectiveAutoTranslate,
    effectiveTargetLanguage,
    autoTranslate,
    conversationTranslationOverrides,
    manuallyTranslated,
    setAutoTranslate,
    setConversationTranslationOverrides,
    setManuallyTranslated,
    setTargetLanguage,
    setTranslationFailures,
    setTranslationMenuOpen,
    setTranslationOriginals,
    setTranslationPending,
    setTranslations,
    targetLanguage,
    translationAttempted,
    translationFailures,
    translationLanguageRef,
    translationMenuOpen,
    translationOriginals,
    translationPending,
    translations,
  };
}
