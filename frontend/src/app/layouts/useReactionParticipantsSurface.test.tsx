// @vitest-environment jsdom
import { act } from "react";
import { createRoot } from "react-dom/client";
import { describe, expect, it, vi } from "vitest";
import { useReactionParticipantsSurface } from "./useReactionParticipantsSurface";

describe("reaction participants surface", () => {
  it("preserves message filters, post portal targets, and session isolation", async () => {
    const env = globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean };
    const previous = env.IS_REACT_ACT_ENVIRONMENT;
    env.IS_REACT_ACT_ENVIRONMENT = true;
    const host = document.createElement("div");
    const portal = document.createElement("div");
    const root = createRoot(host);
    const request = vi.fn(async () => new Response());
    const reactions = [{ emoji: "👍", count: 2 }];
    let surface!: ReturnType<typeof useReactionParticipantsSurface>;
    function Probe({ sessionId }: { sessionId: string }) {
      surface = useReactionParticipantsSurface(sessionId, request);
      return null;
    }
    const render = (sessionId: string) => act(async () => root.render(<Probe sessionId={sessionId} />));
    try {
      await render("A");
      expect(surface.dialog).toBeNull();
      await act(async () => surface.openMessage({ id: 7, reactions }, "👍"));
      expect(surface.dialog?.key).toBe("A:message:7");
      expect(surface.dialog?.props).toMatchObject({ kind: "message", id: 7, initialEmoji: "👍", reactions, request });
      await act(async () => surface.openPost({ id: 7, reactions }, portal));
      expect(surface.dialog?.key).toBe("A:post:7");
      expect(surface.dialog?.props.portalContainer).toBe(portal);
      expect(surface.dialog?.props.initialEmoji).toBeUndefined();
      const staleOpen = surface.openPost;
      const staleClose = surface.dialog!.props.onClose;
      await render("B");
      expect(surface.dialog).toBeNull();
      await render("A");
      expect(surface.dialog).toBeNull();
      await act(async () => surface.openMessage({ id: 9, reactions }));
      await act(async () => { staleOpen({ id: 100 }); staleClose(); });
      expect(surface.dialog?.key).toBe("A:message:9");
      await act(async () => surface.dialog!.props.onClose());
      expect(surface.dialog).toBeNull();
      expect(request).not.toHaveBeenCalled();
    } finally {
      await act(async () => root.unmount());
      env.IS_REACT_ACT_ENVIRONMENT = previous;
    }
  });
});
