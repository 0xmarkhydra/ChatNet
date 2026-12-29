// @vitest-environment jsdom
import { afterEach, describe, expect, it, vi } from "vitest";
import { skyPhase, watchSky } from "./sky";

const at = (hour: number, minute = 0) => new Date(2026, 11, 28, hour, minute);

describe("skyPhase", () => {
  it("follows the local clock", () => {
    expect(skyPhase(at(4, 59))).toBe("night");
    expect(skyPhase(at(6))).toBe("dawn");
    expect(skyPhase(at(12))).toBe("day");
    expect(skyPhase(at(18))).toBe("dusk");
    expect(skyPhase(at(19, 30))).toBe("night");
    expect(skyPhase(at(23))).toBe("night");
  });
});

describe("watchSky", () => {
  afterEach(() => { vi.useRealTimers(); delete document.documentElement.dataset.sky; });

  it("sets the phase now and again as time passes", () => {
    vi.useFakeTimers();
    let now = at(16, 58);
    const stop = watchSky(document.documentElement, () => now);
    expect(document.documentElement.dataset.sky).toBe("day");
    now = at(17, 3);
    vi.advanceTimersByTime(5 * 60_000);
    expect(document.documentElement.dataset.sky).toBe("dusk");
    stop();
  });
});
