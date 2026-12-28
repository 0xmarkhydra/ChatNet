// @vitest-environment jsdom
import { afterEach, describe, expect, it, vi } from "vitest";
import { SHARED_AVATAR, withViewTransition } from "./viewTransition";

// A loose view of document, so tests can add and remove a fake startViewTransition.
const doc = document as unknown as { startViewTransition?: unknown };

function row() {
  const button = document.createElement("button");
  const avatar = document.createElement("div");
  avatar.className = "smart-avatar";
  button.append(avatar);
  document.body.append(button);
  return { button, avatar };
}

function reducedMotion(reduce: boolean) {
  window.matchMedia = vi.fn().mockReturnValue({ matches: reduce }) as unknown as typeof window.matchMedia;
}

afterEach(() => {
  delete doc.startViewTransition;
  delete document.documentElement.dataset.vt;
  document.body.innerHTML = "";
  vi.useRealTimers();
});

describe("withViewTransition", () => {
  it("just runs the update when the browser has no View Transitions", () => {
    reducedMotion(false);
    const update = vi.fn();
    withViewTransition(update, { kind: "tab" });
    expect(update).toHaveBeenCalledOnce();
    expect(document.documentElement.dataset.vt).toBeUndefined();
  });

  it("skips the animation for reduced motion", () => {
    reducedMotion(true);
    const start = vi.fn();
    doc.startViewTransition = start;
    const update = vi.fn();
    withViewTransition(update, { kind: "tab" });
    expect(start).not.toHaveBeenCalled();
    expect(update).toHaveBeenCalledOnce();
  });

  it("names the row avatar for the old screen and hands the name to the new one", async () => {
    reducedMotion(false);
    vi.useFakeTimers();
    const { button, avatar } = row();
    let finish!: () => void;
    let runUpdate!: () => Promise<void> | void;
    doc.startViewTransition = (callback: () => Promise<void> | void) => {
      runUpdate = callback;
      return { finished: new Promise<void>(resolve => { finish = resolve; }) };
    };
    const update = vi.fn();
    withViewTransition(update, { kind: "chat", shared: button });

    // Old snapshot: only the tapped row's avatar carries the shared name.
    expect(avatar.style.getPropertyValue("view-transition-name")).toBe(SHARED_AVATAR);
    expect(document.documentElement.dataset.vt).toBe("chat");

    const done = runUpdate();
    // New snapshot: the row lets go, CSS gives the name to the chat header avatar.
    expect(avatar.style.getPropertyValue("view-transition-name")).toBe("");
    expect(document.documentElement.dataset.vt).toBe("chat-in");
    expect(update).toHaveBeenCalledOnce();
    await vi.runAllTimersAsync();
    await done;

    finish();
    await vi.runAllTimersAsync();
    expect(document.documentElement.dataset.vt).toBeUndefined();
  });
});
