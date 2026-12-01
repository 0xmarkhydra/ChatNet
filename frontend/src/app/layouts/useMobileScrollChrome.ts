import { useEffect, useRef } from "react";
import { useLocation } from "react-router-dom";
import { feedPostIdFromPath } from "../router/routes";

/** Measure mobile chrome; only post detail collapses the main header on scroll. */
export function useMobileScrollChrome(activeTab?: string) {
  const shellRef = useRef<HTMLElement>(null);
  const { pathname } = useLocation();

  useEffect(() => {
    const shell = shellRef.current;
    if (!shell) return;

    const header = shell.querySelector<HTMLElement>(":scope > .chatnet-appbar");
    const navigation = shell.querySelector<HTMLElement>(":scope > .bottom-navigation");
    const measure = () => {
      shell.style.setProperty("--mobile-header-height", `${header?.offsetHeight ?? 0}px`);
      shell.style.setProperty("--mobile-nav-height", `${navigation?.offsetHeight ?? 0}px`);
    };
    const observer = new ResizeObserver(measure);
    if (header) observer.observe(header);
    if (navigation) observer.observe(navigation);
    measure();

    const isPostDetail = feedPostIdFromPath(pathname) !== null;
    const updatePostHeader = (scroller: HTMLElement) => {
      const height = header?.offsetHeight ?? 0;
      const offset = Math.min(height, Math.max(0, scroller.scrollTop));
      shell.style.setProperty("--post-header-collapse", `${offset}px`);
      shell.style.setProperty("--post-header-progress", String(height ? offset / height : 0));
    };
    const onScroll = (event: Event) => {
      const target = event.target;
      if (target instanceof HTMLElement && target.matches('[data-slot="post-detail-scroll"]') && !target.closest("dialog")) {
        updatePostHeader(target);
      }
    };
    if (isPostDetail) {
      shell.addEventListener("scroll", onScroll, true);
      const scroller = shell.querySelector<HTMLElement>('[data-slot="post-detail-scroll"]:not(dialog *)');
      if (scroller) updatePostHeader(scroller);
    }

    return () => {
      shell.removeEventListener("scroll", onScroll, true);
      shell.style.removeProperty("--post-header-collapse");
      shell.style.removeProperty("--post-header-progress");
      observer.disconnect();
      shell.style.removeProperty("--mobile-header-height");
      shell.style.removeProperty("--mobile-nav-height");
    };
  }, [pathname, activeTab]);

  return shellRef;
}