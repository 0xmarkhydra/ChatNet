import { useCallback, useMemo, useRef, useState } from "react";
import { loadAppLocalePreference, loadCachedBundle } from "../lib/i18n";

export type UseAppLocaleStateDeps = {

};

export function useAppLocaleState({

}: UseAppLocaleStateDeps) {
  const [languageSearch, setLanguageSearch] = useState("");
  const [appLocale, setAppLocale] = useState<string>(loadAppLocalePreference);
  const uiBundle = useMemo(() => loadCachedBundle(appLocale), [appLocale]);
  const [localePickerOpen, setLocalePickerOpen] = useState(false);
  const [localeSearch, setLocaleSearch] = useState("");
  const [translationPickerOpen, setTranslationPickerOpen] = useState(false);
  const preferenceRevision = useRef(0);
  const advancePreferenceRevision = useCallback(() => ++preferenceRevision.current, []);
  const [translationPreferencesLoaded, setTranslationPreferencesLoaded] = useState(false);

  return {
    appLocale,
    preferenceRevision,
    advancePreferenceRevision,
    translationPreferencesLoaded,
    setTranslationPreferencesLoaded,
    languageSearch,
    localePickerOpen,
    localeSearch,
    setAppLocale,
    setLanguageSearch,
    setLocalePickerOpen,
    setLocaleSearch,
    setTranslationPickerOpen,
    translationPickerOpen,
    uiBundle,
    uiLocaleLoading: false,
  };
}