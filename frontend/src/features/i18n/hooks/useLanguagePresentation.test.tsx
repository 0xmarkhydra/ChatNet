// @vitest-environment jsdom
import { act } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import { useLanguagePresentation } from "./useLanguagePresentation";
import { loadCachedBundle } from "../lib/i18n";

it("selects locale and target language independently and filters supported app languages", () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const root = createRoot(document.createElement("div"));
  const bundle = loadCachedBundle("en");
  let result!: ReturnType<typeof useLanguagePresentation>;
  function Probe({ search }: { search: string }) {
    result = useLanguagePresentation({ appLocale: "en", targetLanguage: "ja", languageSearch: "", localeSearch: search, translationSettingsSearch: "", uiBundle: bundle });
    return null;
  }
  try {
    act(() => root.render(<Probe search="" />));
    expect(result.effectiveAppLocale).toBe("en");
    expect(result.selectedLanguage.value).toBe("ja");
    expect(result.selectedAppLanguage.value).toBe("en");
    expect(result.visibleLocaleOptions).toHaveLength(5);
    expect(result.uiLocaleContext).toEqual({ locale: "en", bundle });
    act(() => root.render(<Probe search="not-a-language" />));
    expect(result.visibleLocaleOptions).toHaveLength(0);
    expect(result.selectedLanguage.value).toBe("ja");
  } finally { act(() => root.unmount()); vi.unstubAllGlobals(); }
});
