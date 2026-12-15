import { useEffect, type Dispatch, type SetStateAction } from "react";
import type { Session } from "../../../shared/types/session";
import type { ApiRequest } from "../../../shared/types/api";
import { useLatest } from "../../../shared/hooks/useLatest";
import { requestPushConfig } from "../api/push";
import { isPushDisabled, setupOneSignal, type PushState } from "../lib/onesignal";

type BooleanSetter = Dispatch<SetStateAction<boolean>>;
type Options = {
  session: Session | null;
  apiFetch: ApiRequest;
  syncPushState: (state: PushState) => Promise<void>;
  setPushPrompt: BooleanSetter;
  setPushPromptDismissed: BooleanSetter;
  setPushConfigured: BooleanSetter;
  setPushAppId: Dispatch<SetStateAction<string>>;
  setPushEnabled: BooleanSetter;
  setPushInitFailed: BooleanSetter;
};

export function usePushInitialization({
  session, apiFetch, syncPushState, setPushPrompt, setPushPromptDismissed,
  setPushConfigured, setPushAppId, setPushEnabled, setPushInitFailed,
}: Options) {
  const sessionId = session?.sessionId;
  const hasToken = Boolean(session?.token);
  const apiFetchRef = useLatest(apiFetch);
  const syncPushStateRef = useLatest(syncPushState);
  useEffect(() => {
    setPushPrompt(false);
    setPushPromptDismissed(false);
    if (!hasToken) {
      setPushConfigured(false);
      setPushAppId("");
      setPushEnabled(false);
      setPushInitFailed(false);
      return;
    }

    const controller = new AbortController();
    const { signal } = controller;
    async function applyPushState(state: PushState) {
      if (signal.aborted) return;
      setPushEnabled(state.optedIn);
      setPushPrompt(state.supported && state.permission === "default" && !isPushDisabled());
      await syncPushStateRef.current(state);
    }

    void (async () => {
      try {
        const response = await requestPushConfig(apiFetchRef.current, signal);
        if (!response.ok) {
          if (!signal.aborted) setPushConfigured(false);
          return;
        }

        const config = (await response.json()) as {
          configured: boolean;
          appId: string;
        };
        if (signal.aborted) return;

        setPushConfigured(config.configured);
        setPushAppId(config.appId || "");
        setPushInitFailed(false);

        if (!config.configured || !config.appId) return;

        try {
          const state = await setupOneSignal(config.appId, applyPushState, signal);
          await applyPushState(state);
        } catch (error) {
          if (!signal.aborted) {
            setPushEnabled(false);
            setPushInitFailed(true);
            const detail =
              error instanceof Error ? error.message : String(error);
            console.warn("OneSignal init failed:", detail);
          }
        }
      } catch {
        if (!signal.aborted) setPushConfigured(false);
      }
    })();

    return () => controller.abort();
  }, [
    sessionId, hasToken, apiFetchRef, syncPushStateRef, setPushPrompt,
    setPushPromptDismissed, setPushConfigured, setPushAppId, setPushEnabled, setPushInitFailed,
  ]);
}
