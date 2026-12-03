import { useLayoutEffect, useRef } from "react";
import { useLocation } from "react-router-dom";
import { feedPostIdFromPath } from "../router/routes";

/** Keep mobile chrome stable while independently scrolling Chat, Contacts, Feed and Profile. */
export function useMobileScrollChrome(activeTab?: string) {
  const shellRef = useRef<HTMLElement>(null);
  const { pathname, key: historyKey } = useLocation();
  const feedChrome = useRef(new Map<string, boolean>());

  useLayoutEffect(() => {
    const shell = shellRef.current;
    if (!shell) return;
    const chromeCache = feedChrome.current;

    const media = window.matchMedia("(max-width: 760px)");
    const header = shell.querySelector<HTMLElement>(":scope > .chatnet-appbar");
    const navigation = shell.querySelector<HTMLElement>(":scope > .bottom-navigation");
    const previous = new WeakMap<HTMLElement, { top: number; range: number }>();
    let directionDistance = 0;
    let lastDirection = 0;
    let lastScroller: HTMLElement | null = null;
    let hidden = false;
    let touchStart: { x: number; y: number } | null = null;
    let touchTravel = 0;
    let touchDirection: "down" | "up" | null = null;

    // Keep both bars mounted; transition layout and position with one curve.
    // Important utilities override legacy mobile shell styles without changing desktop.
    const motion = ["transition-[translate,margin-bottom]!", "duration-[290ms]!", "ease-[cubic-bezier(0.215,0.61,0.355,1)]!", "motion-reduce:duration-0!"];
    const headerHidden = ["-translate-y-full!", "mb-[calc(-1*var(--mobile-header-height))]!", "pointer-events-none!"];
    const navHidden = ["translate-y-[calc(100%+var(--bottom-nav-offset,16px)+24px)]!", "pointer-events-none!"];
    const setMotion = (enabled: boolean) => {
      for (const bar of [header, navigation]) {
        for (const token of motion) bar?.classList.toggle(token, enabled);
      }
    };
    const setHidden = (next: boolean) => {
      if (hidden === next) return;
      hidden = next;
      shell.classList.toggle("mobile-chrome-hidden", hidden);
      for (const [bar, tokens] of [[header, headerHidden], [navigation, navHidden]] as const) {
        if (!bar) continue;
        for (const token of tokens) bar.classList.toggle(token, hidden);
        bar.inert = hidden;
      }
    };
    const resetMomentum = () => {
      directionDistance = 0;
      lastDirection = 0;
    };
    const reveal = () => {
      setHidden(false);
      resetMomentum();
    };
    const measure = () => {
      shell.style.setProperty("--mobile-header-height", `${header?.offsetHeight ?? 0}px`);
      shell.style.setProperty("--mobile-nav-height", `${navigation?.offsetHeight ?? 0}px`);
    };

    const observer = new ResizeObserver(measure);
    if (header) observer.observe(header);
    if (navigation) observer.observe(navigation);
    measure();
    const isPostDetail = feedPostIdFromPath(pathname) !== null;
    const feedList = activeTab === "feed" && !isPostDetail && (pathname === "/" || pathname === "/feed");
    const restoredChrome = feedList && media.matches ? chromeCache.get(historyKey) : undefined;
    let skipRestoredScroll = restoredChrome !== undefined;
    // Restore chrome before paint, without animating from the detail page geometry.
    setMotion(false);
    if (restoredChrome !== undefined) {
      setHidden(restoredChrome);
      // Commit the restored layout before re-enabling transitions.
      void shell.offsetHeight;
    }
    setMotion(media.matches && !isPostDetail);

    const canScrollChrome = () => !isPostDetail && media.matches && !shell.classList.contains("conversation-open");
    const onScroll = (event: Event) => {
      if (!canScrollChrome()) return;
      const target = event.target;
      if (!(target instanceof HTMLElement) || !shell.contains(target)) return;
      if (target.closest('[role="dialog"], [role="menu"], .app-notifications-overlay')) return;
      if (header?.querySelector(".mobile-search-expanded")) {
        reveal();
        return;
      }

      const range = Math.max(0, target.scrollHeight - target.clientHeight);
      const top = Math.max(0, Math.min(target.scrollTop, range));
      const old = previous.get(target);
      previous.set(target, { top, range });
      if (skipRestoredScroll && target.matches(".feed-view")) {
        skipRestoredScroll = false;
        lastScroller = target;
        resetMomentum();
        return;
      }

      // During the header transition, available scroll space changes each frame.
      // Ignore the browser's resulting scroll correction BEFORE edge detection,
      // otherwise it can reveal and re-hide both bars repeatedly.
      if (range <= 2) {
        // Non-scrollable nested regions must not resurrect the bars.
        return;
      }
      if (old && Math.abs(old.range - range) > 0.5) {
        resetMomentum();
        return;
      }

      // Safari's rubber-band bounce at the bottom produces a small *negative*
      // scroll delta after a downward fling. Do not treat that as an upward
      // user gesture; a genuine upward swipe still reveals the bars.
      if (hidden && old &&
          top >= range - 12 && old.top >= old.range - 12) {
        resetMomentum();
        return;
      }

      // Reaching the end must NOT reveal the bars. A deliberate reverse gesture is required.
      if (lastScroller !== target) {
        lastScroller = target;
        resetMomentum();
      }

      const delta = top - (old?.top ?? 0);
      if (Math.abs(delta) < 1) return;
      // Preserve the direction of fast flicks but avoid excessive momentum from one event.
      const direction = Math.sign(delta);
      // A downward finger flick can produce upward *scroll events* during
      // rubber-band recovery. Only a new upward gesture may reveal the chrome.
      if ((hidden && direction < 0 && touchDirection === "down") || (!hidden && direction > 0 && touchDirection === "up")) {
        resetMomentum();
        return;
      }
      directionDistance = lastDirection === direction
        ? directionDistance + Math.min(Math.abs(delta), 60)
        : Math.min(Math.abs(delta), 60);
      lastDirection = direction;

      const hideAfter = Math.min(90, Math.max(20, range * 0.3));
      // Collapsing the header grows the scrollport; at the very end that clamps
      // scrollTop every frame of the transition and makes the content slide.
      const headerHeight = header?.offsetHeight ?? 0;
      const nearEnd = activeTab !== "chat" && headerHeight > 0 && range - top <= headerHeight;
      if (!hidden && direction > 0 && top > Math.max(hideAfter, headerHeight) && directionDistance >= 20 && !nearEnd) {
        setHidden(true);
        resetMomentum();
      } else if (hidden && direction < 0 && (top <= 1 || directionDistance >= Math.min(20, Math.max(6, range * 0.2)))) {
        reveal();
      }
    };

    // The bottom of a short list may not produce a scroll event. Recognize
    // a real upward-scroll gesture (finger moving down) even at the boundary.
    const onTouchStart = (event: TouchEvent) => {
      const target = event.target;
      const point = event.touches[0];
      skipRestoredScroll = false;
      touchDirection = null;
      touchTravel = 0;
      touchStart = canScrollChrome() && target instanceof HTMLElement && shell.contains(target)
        && !target.closest('[role="dialog"], [role="menu"], .app-notifications-overlay') && point
        ? { x: point.clientX, y: point.clientY } : null;
    };
    const onTouchMove = (event: TouchEvent) => {
      if (!touchStart || !canScrollChrome()) return;
      const point = event.touches[0];
      if (!point) return;
      const dy = point.clientY - touchStart.y;
      const dx = Math.abs(point.clientX - touchStart.x);
      touchStart = { x: point.clientX, y: point.clientY };
      if (Math.abs(dy) <= dx * 1.2) { touchTravel = 0; return; }
      touchTravel = Math.sign(touchTravel) === Math.sign(dy) ? touchTravel + dy : dy;
      if (touchTravel <= -12) {
        touchDirection = "down";
      } else if (touchTravel >= 12) {
        touchDirection = "up";
        if (hidden) reveal();
      }
    };
    const onTouchEnd = () => { touchStart = null; touchTravel = 0; };
    const onWheel = (event: WheelEvent) => {
      if (!canScrollChrome() || Math.abs(event.deltaY) <= Math.abs(event.deltaX)) return;
      const target = event.target;
      if (target instanceof HTMLElement && shell.contains(target)
        && !target.closest('[role="dialog"], [role="menu"], .app-notifications-overlay')) {
        skipRestoredScroll = false;
        touchDirection = null;
        if (hidden && event.deltaY <= -12) reveal();
      }
    };

    const onBreakpointChange = () => { setMotion(media.matches && !isPostDetail); reveal(); };
    const onFocusIn = (event: FocusEvent) => {
      if (event.target instanceof HTMLElement && event.target.matches("input, textarea, [contenteditable='true']")) {
        reveal();
      }
    };

    shell.addEventListener("scroll", onScroll, { capture: true, passive: true });
    shell.addEventListener("touchstart", onTouchStart, { capture: true, passive: true });
    shell.addEventListener("touchmove", onTouchMove, { capture: true, passive: true });
    shell.addEventListener("touchend", onTouchEnd, { capture: true, passive: true });
    shell.addEventListener("touchcancel", onTouchEnd, { capture: true, passive: true });
    shell.addEventListener("wheel", onWheel, { capture: true, passive: true });
    shell.addEventListener("focusin", onFocusIn);
    media.addEventListener("change", onBreakpointChange);

    const updatePostHeader = (scroller: HTMLElement) => {
      const height = header?.offsetHeight ?? 0;
      const offset = Math.min(height, Math.max(0, scroller.scrollTop));
      shell.style.setProperty("--post-header-collapse", `${offset}px`);
      shell.style.setProperty("--post-header-progress", String(height ? offset / height : 0));
    };
    const onPostScroll = (event: Event) => {
      const target = event.target;
      if (target instanceof HTMLElement && target.matches('[data-slot="post-detail-scroll"]') && !target.closest("dialog")) {
        updatePostHeader(target);
      }
    };
    if (isPostDetail) {
      shell.addEventListener("scroll", onPostScroll, true);
      const scroller = shell.querySelector<HTMLElement>('[data-slot="post-detail-scroll"]:not(dialog *)');
      if (scroller) updatePostHeader(scroller);
    }

    return () => {
      if (feedList && media.matches) {
        chromeCache.delete(historyKey);
        chromeCache.set(historyKey, hidden);
        while (chromeCache.size > 50) {
          const oldest = chromeCache.keys().next().value;
          if (oldest === undefined) break;
          chromeCache.delete(oldest);
        }
      }
      shell.removeEventListener("scroll", onScroll, true);
      shell.removeEventListener("touchstart", onTouchStart, true);
      shell.removeEventListener("touchmove", onTouchMove, true);
      shell.removeEventListener("touchend", onTouchEnd, true);
      shell.removeEventListener("touchcancel", onTouchEnd, true);
      shell.removeEventListener("wheel", onWheel, true);
      shell.removeEventListener("focusin", onFocusIn);
      media.removeEventListener("change", onBreakpointChange);
      shell.removeEventListener("scroll", onPostScroll, true);
      shell.style.removeProperty("--post-header-collapse");
      shell.style.removeProperty("--post-header-progress");
      observer.disconnect();
      setMotion(false);
      setHidden(false);
      shell.style.removeProperty("--mobile-header-height");
      shell.style.removeProperty("--mobile-nav-height");
    };
  }, [pathname, historyKey, activeTab]);

  return shellRef;
}