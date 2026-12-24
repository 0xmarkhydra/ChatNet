// @vitest-environment jsdom
import { act } from "react";
import { createRoot } from "react-dom/client";
import { describe, expect, it } from "vitest";
import TypingIndicator from "./TypingIndicator";
import { UiLocaleContext } from "../../../shared/i18n/locale";

describe("TypingIndicator", () => {
  it("renders nothing when nobody is typing", () => {
    const host = document.createElement("div");
    const root = createRoot(host);
    act(() => {
      root.render(<TypingIndicator names={[]} />);
    });
    expect(host.innerHTML).toBe("");
    act(() => root.unmount());
  });

  it("renders single and multiple typing labels with locale", () => {
    const host = document.createElement("div");
    const root = createRoot(host);
    act(() => {
      root.render(
        <UiLocaleContext.Provider value={{ locale: "vi" }}>
          <TypingIndicator names={["Maya"]} />
        </UiLocaleContext.Provider>,
      );
    });
    expect(host.textContent).toContain("Maya đang nhập...");

    act(() => {
      root.render(
        <UiLocaleContext.Provider value={{ locale: "en" }}>
          <TypingIndicator names={["Maya", "Linh"]} />
        </UiLocaleContext.Provider>,
      );
    });
    expect(host.textContent).toContain("2 people are typing...");
    act(() => root.unmount());
  });
});
