import { flushSync } from "react-dom";

type ViewTransitionDocument = Document & {
  startViewTransition?: (update: () => Promise<void> | void) => { finished: Promise<void> };
};

/** Name the CSS gives the avatar that flies from a chat row into the chat header. */
export const SHARED_AVATAR = "sovo-shared-avatar";

export function prefersReducedMotion(): boolean {
  return typeof window.matchMedia === "function" && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
}

// Router updates can land a task later than flushSync; give them a moment before the new snapshot.
const settle = () => new Promise<void>(resolve => window.setTimeout(resolve, 34));

/**
 * Runs a screen change inside a View Transition when the browser has one and the
 * person has not asked for reduced motion; otherwise just runs it.
 * `kind` sets html[data-vt] (e.g. "tab", "chat") so CSS can pick the animation.
 * `shared` is an element in the old screen whose avatar should fly to the new one.
 */
export function withViewTransition(update: () => void, options: { kind?: string; shared?: HTMLElement | null } = {}): void {
  const doc = document as ViewTransitionDocument;
  if (!doc.startViewTransition || prefersReducedMotion() || document.visibilityState !== "visible") {
    update();
    return;
  }
  const root = document.documentElement;
  const avatar = options.shared?.querySelector<HTMLElement>(".smart-avatar") ?? null;
  const kind = options.kind ?? "page";
  root.dataset.vt = kind;
  avatar?.style.setProperty("view-transition-name", SHARED_AVATAR);
  try {
    const transition = doc.startViewTransition(async () => {
      avatar?.style.removeProperty("view-transition-name");
      root.dataset.vt = `${kind}-in`;
      flushSync(update);
      await settle();
    });
    void transition.finished.catch(() => undefined).finally(() => {
      if (root.dataset.vt === `${kind}-in`) delete root.dataset.vt;
    });
  } catch {
    avatar?.style.removeProperty("view-transition-name");
    delete root.dataset.vt;
    update();
  }
}
