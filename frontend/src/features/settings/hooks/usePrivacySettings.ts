import { useState, useEffect, useLayoutEffect, useMemo, useRef } from "react";
import { createUiTranslator, type CopyBundle } from "../../../shared/i18n/locale";
import { loadPrivacy, savePrivacySettings } from "../api/privacy";
import type { UserPrivacy } from "../../profile";
import type { ToastKind } from "../../../shared/types/notice";
import { type Session } from "../../../shared/types/session";
import { useLatest } from "../../../shared/hooks/useLatest";
import { useScopedState } from "../../../shared/hooks/useScopedState";

export type UsePrivacySettingsDeps = {
  apiFetch: (path: string, init?: RequestInit) => Promise<Response>;
  session: Session | null;
  locale?: string;
  bundle?: CopyBundle;
  setNotice?: (message: string, kind?: ToastKind) => void;
};

export function usePrivacySettings({
  apiFetch,
  session,
  setNotice,
  locale = "vi",
  bundle,
}: UsePrivacySettingsDeps) {
  // Reset synchronously on a session change; callbacks from an old visit
  // cannot expose that account's settings or overwrite the current account.
  const scope = JSON.stringify([session?.sessionId || "", session?.token || ""]);
  const [privacy, setPrivacy] = useScopedState<UserPrivacy | null>(scope, null);
  const apiFetchRef = useLatest(apiFetch);
  const visit = useMemo(() => ({ scope }), [scope]);
  const savingVisitRef = useRef<typeof visit | null>(null);
  const activeVisitRef = useRef<typeof visit | null>(null);
  useLayoutEffect(() => {
    activeVisitRef.current = visit;
    return () => { activeVisitRef.current = null; };
  }, [visit]);
  const translateRef = useLatest(createUiTranslator(locale, bundle));
  const [privacyBusy, setPrivacyBusy] = useScopedState(scope, false);
  const [privacyLoading, setPrivacyLoading] = useScopedState(scope, false);
  const [privacyError, setPrivacyError] = useScopedState(scope, "");
  const [privacyRetry, setPrivacyRetry] = useState(0);
  useEffect(() => {
    if (!session?.token) {
      setPrivacy(null);
      setPrivacyBusy(false);
      setPrivacyError("");
      setPrivacyLoading(false);
      return;
    }
    const controller = new AbortController();
    setPrivacy(null);
    setPrivacyBusy(false);
    setPrivacyLoading(true);
    setPrivacyError("");
    loadPrivacy(apiFetchRef.current, controller.signal)
      .then(async (response) => {
        if (!response.ok) throw new Error("Không thể tải quyền riêng tư.");
        return response.json() as Promise<UserPrivacy>;
      })
      .then((value) => {
        if (!controller.signal.aborted) setPrivacy(value);
      })
      .catch(() => {
        if (!controller.signal.aborted)
          setPrivacyError("Không thể tải cài đặt riêng tư.");
      })
      .finally(() => {
        if (!controller.signal.aborted) setPrivacyLoading(false);
      });
    return () => controller.abort();
  }, [session?.sessionId, session?.token, privacyRetry, apiFetchRef, setPrivacy, setPrivacyBusy, setPrivacyError, setPrivacyLoading]);

  async function changePrivacy(key: keyof UserPrivacy) {
    if (!privacy || privacyBusy) return;
    await savePrivacy({ ...privacy, [key]: !privacy[key] });
  }

  async function savePrivacy(next: UserPrivacy) {
    if (!privacy || privacyBusy || !session?.sessionId ||
        activeVisitRef.current !== visit || savingVisitRef.current === visit) return;
    savingVisitRef.current = visit;
    setPrivacyBusy(true);
    try {
      const response = await savePrivacySettings(apiFetch, next);
      const result = (await response
        .json()
        .catch(() => null)) as UserPrivacy | null;
      if (activeVisitRef.current !== visit) return;
      if (!response.ok || !result)
        throw new Error("Không lưu được quyền riêng tư.");
      setPrivacy(result);
      setPrivacyError("");
      setNotice?.(translateRef.current("notifications.system.privacySaved"));
    } catch {
      if (activeVisitRef.current === visit) {
        setPrivacyError(translateRef.current("settings.saveFailed"));
        setNotice?.(translateRef.current("notifications.system.privacyFailed"), "error");
      }
    } finally {
      if (savingVisitRef.current === visit) savingVisitRef.current = null;
      if (activeVisitRef.current === visit) setPrivacyBusy(false);
    }
  }

  return {
    changePrivacy,
    savePrivacy,
    privacy,
    privacyBusy,
    privacyError,
    privacyLoading,
    setPrivacy,
    setPrivacyBusy,
    setPrivacyError,
    setPrivacyRetry,
  };
}