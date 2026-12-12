// @vitest-environment jsdom
import { act, type ComponentProps } from "react";
import { createRoot } from "react-dom/client";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { Tab } from "../../shared/types/navigation";
import BottomNavigation from "./BottomNavigation";

type Translation = ComponentProps<typeof BottomNavigation>["t"];

vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
vi.stubGlobal("ResizeObserver", class {
  observe() {}
  disconnect() {}
});
Object.defineProperty(window, "matchMedia", {
  configurable: true,
  value: vi.fn((query: string) => ({
    matches: query.includes("max-width: 760px"),
    media: query,
    onchange: null,
    addListener: vi.fn(),
    removeListener: vi.fn(),
    addEventListener: vi.fn(),
    removeEventListener: vi.fn(),
    dispatchEvent: vi.fn(),
  })),
});

const roots: Array<{ unmount: () => void; element: HTMLElement }> = [];

function renderNavigation(tab: Tab, unreadTotal = 0) {
  const element = document.createElement("div");
  document.body.append(element);
  const root = createRoot(element);
  roots.push({ unmount: () => root.unmount(), element });
  const switchTab = vi.fn();
  const labels: Record<string, string> = {
    "nav.chat": "Messages",
    "nav.chatUnread": "unread messages",
    "nav.contacts": "Friends",
    "nav.market": "Market",
    "nav.discover": "Explore",
    "nav.feed": "Feed",
    "nav.profile": "Profile",
  };
  const t: Translation = (key) => labels[String(key)] ?? String(key);

  act(() => root.render(
    <BottomNavigation
      tab={tab}
      t={t}
      switchTab={switchTab}
      unreadTotal={unreadTotal}
      username="user"
      displayName="User"
    />,
  ));

  const button = (label: string) => {
    const found = Array.from(element.querySelectorAll("button")).find(
      (node) => node.getAttribute("aria-label") === label,
    );
    if (!found) throw new Error(`Missing bottom navigation button: ${label}`);
    return found;
  };

  return {
    element,
    button,
    switchTab,
    nav: element.querySelector("nav") as HTMLElement,
    pill: element.querySelector(".nav-liquid-pill") as HTMLElement,
  };
}

afterEach(() => {
  while (roots.length) {
    const entry = roots.pop()!;
    act(() => entry.unmount());
    entry.element.remove();
  }
  vi.clearAllMocks();
});

describe("BottomNavigation mobile dock", () => {
  it("uses the marketplace as the third dock destination", () => {
    const { button, switchTab, nav, element } = renderNavigation("market");
    expect(button("Market").getAttribute("aria-current")).toBe("page");
    expect(element.querySelector('button[aria-label="Explore"]')).toBeNull();
    expect(nav.style.getPropertyValue("--nav-active-center")).not.toBe("-1000px");

    act(() => button("Market").click());
    expect(switchTab).toHaveBeenCalledWith("market");
  });

  it("keeps the unread count and its accessible description on Messages", () => {
    const { button, element } = renderNavigation("chat", 100);
    const messages = button("Messages");
    expect(messages.textContent).toContain("99+");

    const descriptionId = messages.getAttribute("aria-describedby");
    expect(descriptionId).toBeTruthy();
    expect(element.querySelector(`#${descriptionId}`)?.textContent).toContain("chưa đọc");
  });

  it("does not show an active orb on a route outside the dock", () => {
    const { nav, pill } = renderNavigation("discover");
    expect(nav.style.getPropertyValue("--nav-active-center")).toBe("-1000px");
    expect(pill.style.opacity).toBe("0");
  });
});
