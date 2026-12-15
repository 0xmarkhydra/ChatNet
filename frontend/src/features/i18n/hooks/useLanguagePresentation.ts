import { useMemo } from "react";
import { isAppLocale } from "../../../shared/i18n/supportedLocales";
import { resolveEffectiveLocale, translateUI, UI_MESSAGES, type UIBundle } from "../lib/i18n";
import { buildAppLanguageOptions, buildLanguageOptions, filterLanguageOptions } from "../utils/languages";

/** Owns language-picker projections without changing preference persistence. */
export function useLanguagePresentation({ appLocale, targetLanguage, languageSearch, localeSearch, translationSettingsSearch, uiBundle }: {
  appLocale: string; targetLanguage: string; languageSearch: string; localeSearch: string;
  translationSettingsSearch: string; uiBundle: UIBundle;
}) {
  const effectiveAppLocale = resolveEffectiveLocale(
    appLocale,
    isAppLocale,
  );
  const interfaceLocale = effectiveAppLocale || "vi";
  const languageOptions = useMemo(
    () => buildLanguageOptions(interfaceLocale),
    [interfaceLocale],
  );
  const selectedLanguage =
    languageOptions.find((language) => language.value === targetLanguage) ||
    languageOptions[0];
  const visibleLanguageOptions = useMemo(
    () => filterLanguageOptions(languageOptions, languageSearch),
    [languageOptions, languageSearch],
  );
  const visibleLocaleOptions = useMemo(
    () => filterLanguageOptions(buildAppLanguageOptions(interfaceLocale), localeSearch),
    [interfaceLocale, localeSearch],
  );
  const visibleTranslationSettingsOptions = useMemo(
    () => filterLanguageOptions(languageOptions, translationSettingsSearch),
    [languageOptions, translationSettingsSearch],
  );
  const selectedAppLanguage =
    languageOptions.find((language) => language.value === effectiveAppLocale) ||
    languageOptions[0];
  const t = (key: keyof typeof UI_MESSAGES) => translateUI(uiBundle, key);
  const uiLocaleContext = useMemo(() => ({ locale: effectiveAppLocale, bundle: uiBundle }), [effectiveAppLocale, uiBundle]);

  return { effectiveAppLocale, languageOptions, selectedLanguage, visibleLanguageOptions, visibleLocaleOptions, visibleTranslationSettingsOptions, selectedAppLanguage, t, uiLocaleContext };
}
