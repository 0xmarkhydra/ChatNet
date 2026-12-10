import type { Tab } from "../../../shared/types/navigation";
import { useScopedState } from "../../../shared/hooks/useScopedState";
import type { MobileProfileSettingsView } from "../components/MobileProfileSettings";
import type { useProfileState } from "./useProfileState";

type State = Pick<ReturnType<typeof useProfileState>, "isProfileDesktop" | "profileTimelineOpen" | "setProfileTimelineOpen" | "profileIdentityRef">;

/** Mobile settings belongs to a profile visit, with focus restoration on timeline close. */
export function useProfileSurfaceUi({ state, tab, sessionId, desktopProfileSettings }: {
  state: State; tab: Tab; sessionId: string | null; desktopProfileSettings: boolean;
}) {
  const { isProfileDesktop, profileTimelineOpen, setProfileTimelineOpen, profileIdentityRef } = state;
  const desktopProfileOverview = isProfileDesktop && !desktopProfileSettings;
  const mobileSettingsScope = tab === "profile" && profileTimelineOpen && !isProfileDesktop ? sessionId : null;
  const [mobileSettingsView, setMobileSettingsView] = useScopedState<MobileProfileSettingsView>(mobileSettingsScope, null);
  function closeProfileTimeline() {
    setProfileTimelineOpen(false);
    requestAnimationFrame(() => profileIdentityRef.current?.focus());
  }
  return { desktopProfileOverview, mobileSettingsScope, mobileSettingsView, setMobileSettingsView, closeProfileTimeline };
}
