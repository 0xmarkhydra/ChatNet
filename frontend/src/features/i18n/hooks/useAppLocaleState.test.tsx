// @vitest-environment jsdom
import { act } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import { useAppLocaleState } from "./useAppLocaleState";

it("shares the preference revision across renders and preserves the loaded flag", () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const root = createRoot(document.createElement("div"));
  let result!: ReturnType<typeof useAppLocaleState>;
  function Probe() { result = useAppLocaleState({}); return null; }
  try {
    act(() => root.render(<Probe />));
    const revision = result.preferenceRevision;
    const advance = result.advancePreferenceRevision;
    expect(revision.current).toBe(0);
    expect(result.translationPreferencesLoaded).toBe(false);
    expect(advance()).toBe(1);
    act(() => { result.setTranslationPreferencesLoaded(true); result.setAppLocale("en"); });
    expect(result.preferenceRevision).toBe(revision);
    expect(result.advancePreferenceRevision).toBe(advance);
    expect(result.translationPreferencesLoaded).toBe(true);
    expect(advance()).toBe(2);
    expect(revision.current).toBe(2);
    act(() => result.setTranslationPreferencesLoaded(false));
    expect(result.translationPreferencesLoaded).toBe(false);
  } finally { act(() => root.unmount()); vi.unstubAllGlobals(); }
});
