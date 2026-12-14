import { useEffect, useState } from "react";
import type { Notice } from "../../shared/types/api";
import { sourceCopyBundle } from "../../shared/i18n/locale";
import { useLatest } from "../../shared/hooks/useLatest";

function isStandaloneDisplay() {
  const navigatorWithStandalone = navigator as Navigator & { standalone?: boolean };
  return window.matchMedia("(display-mode: standalone)").matches ||
    navigatorWithStandalone.standalone === true;
}

/** Own installed display mode, pending install prompt and installation notice. */
export function useAppInstallState({ clearInstallPrompt, setNotice }: { clearInstallPrompt: (value: null) => void; setNotice: Notice }) {
  const [isStandalone, setIsStandalone] = useState(() =>
    typeof window !== "undefined" && isStandaloneDisplay(),
  );
  const installedRef = useLatest({ clearInstallPrompt, setNotice });

  useEffect(() => {
    const media = window.matchMedia("(display-mode: standalone)");
    const syncDisplayMode = () => setIsStandalone(isStandaloneDisplay());
    const installed = () => {
      setIsStandalone(true);
      installedRef.current.clearInstallPrompt(null);
      installedRef.current.setNotice(sourceCopyBundle["copy.notifications.system.appInstalled"]);
    };

    media.addEventListener("change", syncDisplayMode);
    window.addEventListener("appinstalled", installed);
    return () => {
      media.removeEventListener("change", syncDisplayMode);
      window.removeEventListener("appinstalled", installed);
    };
  }, [installedRef]);

  return isStandalone;
}