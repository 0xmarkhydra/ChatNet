// @vitest-environment jsdom
import { act } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import { useChatTranslationSettingsUi } from "./useChatTranslationSettingsUi";

it("resets the room visit and ignores old setters across A-B-A, preserving existing search behavior", () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const root = createRoot(document.createElement("div"));
  let result!: ReturnType<typeof useChatTranslationSettingsUi>;
  function Probe({ user, room }: { user: number; room: number }) {
    result = useChatTranslationSettingsUi(user, room);
    return null;
  }
  const render = (user: number, room: number) => act(() => root.render(<Probe user={user} room={room} />));
  try {
    render(1, 7);
    const stale = result.setTranslationSettingsConversationId;
    act(() => { stale(7); result.setTranslationSettingsSearch("English"); });
    expect(result.translationSettingsConversationId).toBe(7);
    render(1, 8);
    expect(result.translationSettingsConversationId).toBeNull();
    render(1, 7);
    act(() => stale(7));
    expect(result.translationSettingsConversationId).toBeNull();
    expect(result.translationSettingsSearch).toBe("English");
    act(() => result.setTranslationSettingsConversationId(7));
    render(2, 7);
    expect(result.translationSettingsConversationId).toBeNull();
  } finally { act(() => root.unmount()); vi.unstubAllGlobals(); }
});
