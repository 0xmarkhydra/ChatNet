// @vitest-environment jsdom
import { act } from "react";
import { createRoot } from "react-dom/client";
import { MemoryRouter, useNavigate } from "react-router-dom";
import { afterEach, describe, expect, it, vi } from "vitest";
import { useMobileScrollChrome } from "./useMobileScrollChrome";

afterEach(() => vi.unstubAllGlobals());

function ScrollShell({ activeTab = "feed", showHeader = true }: { activeTab?: string; showHeader?: boolean }) {
  const ref = useMobileScrollChrome(activeTab);
  return (
    <main ref={ref} className="modern-shell app-layout">
      {showHeader && <header className="chatnet-appbar">Header</header>}
      <section><input aria-label="Search" /></section>
      <nav className="bottom-navigation">Navigation</nav>
    </main>
  );
}

describe("mobile scroll chrome", () => {
  const stubMobile = (matches: boolean) => vi.stubGlobal("matchMedia", vi.fn(() => ({ matches, addEventListener() {}, removeEventListener() {} })));
  it.each(["feed", "chat", "contacts", "profile", "discover"])("hides both bars and reveals on reverse scroll on %s", (activeTab) => {
    stubMobile(true);
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
    vi.stubGlobal("ResizeObserver", class { observe() {} disconnect() {} });
    const host = document.createElement("div");
    document.body.append(host);
    const root = createRoot(host);
    try {
      act(() => root.render(<MemoryRouter><ScrollShell activeTab={activeTab} /></MemoryRouter>));
      const shell = host.querySelector("main")!;
      const scroller = host.querySelector("section")!;
      Object.defineProperty(scroller, "scrollHeight", { value: 1200 });
      Object.defineProperty(scroller, "clientHeight", { value: 400 });
      const scroll = (top: number) => {
        scroller.scrollTop = top;
        act(() => scroller.dispatchEvent(new Event("scroll")));
      };
      scroll(0);
      scroll(60);
      expect(shell.classList.contains("mobile-chrome-hidden")).toBe(false);
      scroll(150);
      expect(shell.classList.contains("mobile-chrome-hidden")).toBe(true);
      expect(host.querySelector("header")!.classList.contains("-translate-y-full!")).toBe(true);
      expect(host.querySelector("nav")!.classList.contains("translate-y-[calc(100%+var(--bottom-nav-offset,16px)+24px)]!")).toBe(true);
      expect(host.querySelector("header")!.inert).toBe(true);
      expect(host.querySelector("nav")!.inert).toBe(true);
      expect(host.querySelector("header")!.classList.contains("transition-[translate,margin-bottom]!")).toBe(true);
      scroll(800);
      scroll(795); // bounce at the bottom must not reveal the bars
      expect(shell.classList.contains("mobile-chrome-hidden")).toBe(true);
      act(() => scroller.dispatchEvent(new WheelEvent("wheel", { bubbles: true, deltaY: -20 })));
      expect(shell.classList.contains("mobile-chrome-hidden")).toBe(false);
      expect(host.querySelector("header")!.classList.contains("-translate-y-full!")).toBe(false);
      expect(host.querySelector("nav")!.classList.contains("translate-y-[calc(100%+var(--bottom-nav-offset,16px)+24px)]!")).toBe(false);
      expect(host.querySelector("header")!.inert).toBe(false);
      expect(host.querySelector("nav")!.inert).toBe(false);
    } finally {
      act(() => root.unmount());
      host.remove();
    }
  });

  it("restores the hidden Feed chrome when returning from a post", () => {
    stubMobile(true);
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
    vi.stubGlobal("ResizeObserver", class { observe() {} disconnect() {} });
    const host = document.createElement("div");
    document.body.append(host);
    const root = createRoot(host);
    function Probe() {
      const navigate = useNavigate();
      return <><button onClick={() => navigate("/alice/post/42")}>Open</button>
        <button onClick={() => navigate(-1)}>Back</button><ScrollShell /></>;
    }
    try {
      act(() => root.render(<MemoryRouter><Probe /></MemoryRouter>));
      const shell = host.querySelector("main")!;
      const scroller = host.querySelector("section")!;
      scroller.classList.add("feed-view");
      Object.defineProperty(scroller, "scrollHeight", { value: 1200 });
      Object.defineProperty(scroller, "clientHeight", { value: 400 });
      scroller.scrollTop = 150;
      act(() => scroller.dispatchEvent(new Event("scroll")));
      expect(shell.classList.contains("mobile-chrome-hidden")).toBe(true);
      act(() => host.querySelectorAll("button")[0].click());
      expect(shell.classList.contains("mobile-chrome-hidden")).toBe(false);
      act(() => host.querySelectorAll("button")[1].click());
      expect(shell.classList.contains("mobile-chrome-hidden")).toBe(true);
      act(() => scroller.dispatchEvent(new Event("scroll")));
      expect(shell.classList.contains("mobile-chrome-hidden")).toBe(true);
    } finally {
      act(() => root.unmount());
      host.remove();
    }
  });

  it("measures both bars, updates on resize, handles an absent header and cleans up", () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
    stubMobile(true);
    let measure: () => void = () => {};
    const observe = vi.fn();
    const disconnect = vi.fn();
    vi.stubGlobal("ResizeObserver", class {
      constructor(callback: () => void) { measure = callback; }
      observe = observe;
      disconnect = disconnect;
    });
    const host = document.createElement("div");
    document.body.append(host);
    const root = createRoot(host);
    try {
      act(() => root.render(<MemoryRouter><ScrollShell /></MemoryRouter>));
      const shell = host.querySelector("main")!;
      const header = host.querySelector("header")!;
      const nav = host.querySelector("nav")!;
      Object.defineProperty(header, "offsetHeight", { value: 64 });
      Object.defineProperty(nav, "offsetHeight", { value: 56 });
      act(() => measure());
      expect(observe).toHaveBeenCalledWith(header);
      expect(observe).toHaveBeenCalledWith(nav);
      expect(shell.style.getPropertyValue("--mobile-header-height")).toBe("64px");
      expect(shell.style.getPropertyValue("--mobile-nav-height")).toBe("56px");
      act(() => root.render(<MemoryRouter><ScrollShell activeTab="profile" showHeader={false} /></MemoryRouter>));
      expect(shell.style.getPropertyValue("--mobile-header-height")).toBe("0px");
      expect(shell.style.getPropertyValue("--mobile-nav-height")).toBe("56px");
      expect(disconnect).toHaveBeenCalledOnce();
    } finally {
      act(() => root.unmount());
      host.remove();
    }
    expect(disconnect).toHaveBeenCalledTimes(2);
  });
});