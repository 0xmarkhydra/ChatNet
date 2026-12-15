import { useEffect } from "react";

/** Synchronize the document's language attribute with the app locale. */
export function useDocumentLocale(locale: string) {
  useEffect(() => {
    document.documentElement.lang = locale === "zh" ? "zh-Hans" : locale;
  }, [locale]);
}
