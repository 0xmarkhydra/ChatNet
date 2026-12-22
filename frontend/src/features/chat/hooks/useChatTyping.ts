import { useCallback, useEffect, useRef, useState } from "react";
import { sendTypingIndicator } from "../api/chatLock";
import type { ApiRequest } from "../../../shared/types/api";

type TypingDetail = {
  conversationId: number;
  senderId: number;
  displayName: string;
};

/** Listens for SSE typing events in the active room and throttles outgoing signals. */
export function useChatTyping(request: ApiRequest, conversationId: number | null) {
  const [senders, setSenders] = useState<Record<number, string>>({});
  const timers = useRef<Map<number, number>>(new Map());
  const lastSentRef = useRef(0);

  useEffect(() => {
    const activeTimers = timers.current;
    setSenders({});
    activeTimers.forEach((id) => window.clearTimeout(id));
    activeTimers.clear();
    if (!conversationId) return;

    const handler = (event: Event) => {
      const detail = (event as CustomEvent<TypingDetail>).detail;
      if (!detail || detail.conversationId !== conversationId || !detail.senderId) return;
      const name = detail.displayName.trim();
      if (!name) return;
      const prev = activeTimers.get(detail.senderId);
      if (prev) window.clearTimeout(prev);
      setSenders((curr) => ({ ...curr, [detail.senderId]: name }));
      const timeoutId = window.setTimeout(() => {
        activeTimers.delete(detail.senderId);
        setSenders((curr) => {
          if (!(detail.senderId in curr)) return curr;
          const next = { ...curr };
          delete next[detail.senderId];
          return next;
        });
      }, 4000);
      activeTimers.set(detail.senderId, timeoutId);
    };

    window.addEventListener("chatnet:conversation-typing", handler);
    return () => {
      window.removeEventListener("chatnet:conversation-typing", handler);
      activeTimers.forEach((id) => window.clearTimeout(id));
      activeTimers.clear();
    };
  }, [conversationId]);

  const notifyTyping = useCallback(() => {
    if (!conversationId) return;
    const now = Date.now();
    if (now - lastSentRef.current < 2000) return;
    lastSentRef.current = now;
    void sendTypingIndicator(request, conversationId).catch(() => {});
  }, [request, conversationId]);

  return { typingNames: Object.values(senders), notifyTyping };
}
