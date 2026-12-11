// @vitest-environment jsdom
import { act, useEffect } from "react";
import { createRoot } from "react-dom/client";
import { afterEach, expect, it, vi } from "vitest";
import { Link, MemoryRouter, Route, Routes } from "react-router-dom";
import AppLayout from "./AppLayout";
import PageRoute from "../router/PageRoute";

vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
vi.stubGlobal("matchMedia", () => ({ matches: false, addEventListener: vi.fn(), removeEventListener: vi.fn() }));
vi.stubGlobal("ResizeObserver", class { observe() {} disconnect() {} });
const dispose: Array<() => void> = [];
afterEach(() => {
  while (dispose.length) dispose.pop()!();
});



it("renders header and sidebar around the outlet without extra DOM wrappers", () => {
  const container = document.createElement("div");
  document.body.append(container);
  const root = createRoot(container);
  const onShellMount = vi.fn();

  function Shell() {
    useEffect(() => {
      onShellMount();
    }, []);
    return (
      <AppLayout
        interpretation={{ request: vi.fn(), accountId: 1 }}
        className="app-shell modern-shell app-layout"
        sidebar={<aside className="app-sidebar">Navigation</aside>}
        overlays={<div data-testid="overlay">Overlay</div>}
        header={<header className="chatnet-appbar">Header</header>}
        beforePage={<output data-testid="notice">Notice</output>}
        outletContext={{
          frameClassName: "",
          beforeFeed: null,
          contacts: <p data-testid="page">Stable page content</p>,
          search: null,
          discover: null,
          market: null,
          notifications: null,
          profile: null,
          travel: <div>travel page</div>,
          afterFeed: null,
          feed: <p data-testid="page">Stable page content</p>,
          chat: null,
        }}
      >
        <div data-testid="after-page">Dialogs</div>
      </AppLayout>
    );
  }

  act(() => root.render(
    <MemoryRouter initialEntries={["/feed"]}>
      <Routes>
        <Route element={<Shell />}>
          <Route path="feed" element={<PageRoute page="feed" />} />
          <Route path="contacts" element={<PageRoute page="contacts" />} />
          <Route path="profile" element={<PageRoute page="profile" />} />
          <Route path="users/:username" element={<PageRoute page="profile" />} />
          <Route path="settings" element={<PageRoute page="profile" />} />
          <Route path="discover" element={<PageRoute page="discover" />} />
          <Route path="chat" element={<PageRoute page="chat" />} />
          <Route path="chat/:conversationId" element={<PageRoute page="chat" />} />
        </Route>
      </Routes>
      <Link to="/contacts" data-testid="navigate">Contacts</Link>
      <Link to="/profile" data-testid="own-profile">Profile</Link>
      <Link to="/users/example" data-testid="visitor-profile">Visitor</Link>
      <Link to="/settings" data-testid="settings">Settings</Link>
      <Link to="/feed" data-testid="feed">Feed</Link>
      <Link to="/chat" data-testid="chat">Chat</Link>
      <Link to="/chat/123" data-testid="thread">Thread</Link>
    </MemoryRouter>,
  ));

  const app = container.querySelector("main");
  expect(app?.children.length).toBe(7);
  expect(Array.from(app?.children ?? []).map(child => child.tagName.toLowerCase())).toEqual([
    "aside", "div", "header", "output", "section", "div", "button",
  ]);
  expect(container.querySelector(".modern-frame")?.parentElement).toBe(app);
  expect(container.querySelector('[data-testid="page"]')?.textContent).toBe("Stable page content");

  act(() => container.querySelector<HTMLAnchorElement>('[data-testid="navigate"]')!.click());
  expect(onShellMount).toHaveBeenCalledTimes(1);
  expect(container.querySelector(".app-sidebar")).not.toBeNull();
  expect(container.querySelector(".chatnet-appbar")).not.toBeNull();
  expect(container.querySelector('[data-testid="page"]')?.textContent).toBe("Stable page content");

  for (const destination of ["own-profile", "visitor-profile", "settings", "feed"]) {
    act(() => container.querySelector<HTMLAnchorElement>(`[data-testid="${destination}"]`)!.click());
    const profileRoute = destination === "own-profile" || destination === "visitor-profile";
    expect(Boolean(container.querySelector(".chatnet-appbar"))).toBe(!profileRoute);
    expect(Boolean(container.querySelector('[data-testid="global-interpretation-shortcut"]'))).toBe(!profileRoute);
    expect(container.querySelector(".app-sidebar")).not.toBeNull();
    expect(onShellMount).toHaveBeenCalledTimes(1);
    expect(app?.style.getPropertyValue("--mobile-header-height")).toBe("0px");
  }

  for (const destination of ["chat", "thread"]) {
    act(() => container.querySelector<HTMLAnchorElement>(`[data-testid="${destination}"]`)!.click());
    expect(Boolean(container.querySelector('[data-testid="global-interpretation-shortcut"]'))).toBe(destination === "chat");
  }
  act(() => container.querySelector<HTMLAnchorElement>('[data-testid="chat"]')!.click());
  const shortcut = container.querySelector<HTMLButtonElement>('[data-testid="global-interpretation-shortcut"]')!;
  expect(shortcut.getAttribute("aria-haspopup")).toBe("dialog");
  expect(shortcut.querySelector(".interpretation-shortcut-label")?.textContent).toBe(shortcut.getAttribute("aria-label"));
  act(() => shortcut.click());
  expect(container.querySelector('[data-testid="global-interpretation-shortcut"]')).toBeNull();
  expect(document.querySelectorAll(".live-interpretation-modal")).toHaveLength(1);
  act(() => document.querySelector<HTMLButtonElement>(".live-interpretation-heading button")!.click());
  expect(document.querySelector(".live-interpretation-modal")).toBeNull();
  expect(container.querySelector('[data-testid="global-interpretation-shortcut"]')).not.toBeNull();

  dispose.push(() => {
    act(() => root.unmount());
    container.remove();
  });
});