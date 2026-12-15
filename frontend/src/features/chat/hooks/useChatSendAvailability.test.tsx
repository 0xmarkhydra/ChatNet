// @vitest-environment jsdom
import { act } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import { useChatSendAvailability } from "./useChatSendAvailability";

it("allows attachments without text but blocks every send path when busy or blocked", () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const root = createRoot(document.createElement("div"));
  const base: Parameters<typeof useChatSendAvailability>[0] = {
    activeConversationId: 1, conversationBlocked: false, mediaUploading: null,
    messageSending: false, messageText: " ", messageAttachments: [],
  };
  let result!: ReturnType<typeof useChatSendAvailability>;
  function Probe({ props }: { props: typeof base }) { result = useChatSendAvailability(props); return null; }
  const render = (patch: Partial<typeof base>) => act(() => root.render(<Probe props={{ ...base, ...patch }} />));
  try {
    render({});
    expect(result).toEqual({ canSend: false, canSendSticker: true, canSendLike: true });
    render({ messageAttachments: [{}] });
    expect(result.canSend).toBe(true);
    for (const patch of [{ conversationBlocked: true }, { messageSending: true }, { mediaUploading: "story" as const }, { activeConversationId: null }]) {
      render({ messageText: "hi", ...patch });
      expect(result).toEqual({ canSend: false, canSendSticker: false, canSendLike: false });
    }
  } finally { act(() => root.unmount()); vi.unstubAllGlobals(); }
});
