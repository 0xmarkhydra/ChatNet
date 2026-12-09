import { useState } from "react";
import { usePushSettings, type UsePushSettingsDeps } from "./usePushSettings";
import { usePushInitialization } from "./usePushInitialization";

type Options = Omit<UsePushSettingsDeps,
  "pushAppId" | "pushBusy" | "pushConfigured" | "pushEnabled" | "pushInitFailed" |
  "setPushBusy" | "setPushEnabled" | "setPushInitFailed" | "setPushPrompt">;

export function usePushController(options: Options) {
  const [pushConfigured, setPushConfigured] = useState(false);
  const [pushAppId, setPushAppId] = useState("");
  const [pushEnabled, setPushEnabled] = useState(false);
  const [pushBusy, setPushBusy] = useState(false);
  const [pushInitFailed, setPushInitFailed] = useState(false);
  const [pushPrompt, setPushPrompt] = useState(false);
  const [pushPromptDismissed, setPushPromptDismissed] = useState(false);
  const { syncPushState, ...actions } = usePushSettings({
    ...options, pushAppId, pushBusy, pushConfigured, pushEnabled, pushInitFailed,
    setPushBusy, setPushEnabled, setPushInitFailed, setPushPrompt,
  });
  usePushInitialization({
    session: options.session, apiFetch: options.apiFetch, syncPushState,
    setPushPrompt, setPushPromptDismissed, setPushConfigured, setPushAppId,
    setPushEnabled, setPushInitFailed,
  });
  return {
    ...actions, pushEnabled, pushBusy,
    showPushPrompt: pushPrompt && !pushPromptDismissed && !pushEnabled,
    dismissPushPrompt: () => setPushPromptDismissed(true),
  };
}