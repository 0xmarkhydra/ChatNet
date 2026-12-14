import { useScopedState } from "../../../shared/hooks/useScopedState";
import type { MobileProfileSettingsView } from "../components/MobileProfileSettings";
import type { useProfileState } from "./useProfileState";

type State = Pick<ReturnType<typeof useProfileState>, "isProfileDesktop" | "profileTimelineOpen" | "setProfileTimelineOpen" | "profileIdentityRef">;

/** Mobile settings belongs to a profile visit, with focus restoration on timeline close. */
export function useProfileSurfaceUi({ state, ownProfileRoute, sessionId }: {
  state: State; ownProfileRoute: boolean; sessionId: string | null;
}) {
  const { isProfileDesktop, profileTimelineOpen, setProfileTimelineOpen, profileIdentityRef } = state;
  const desktopProfileOverview = ownProfileRoute && isProfileDesktop;
  const profileTimelineVisible = ownProfileRoute && (profileTimelineOpen || desktopProfileOverview);
  const mobileSettingsScope = profileTimelineVisible && !isProfileDesktop ? sessionId : null;
  const [mobileSettingsView, setMobileSettingsView] = useScopedState<MobileProfileSettingsView>(mobileSettingsScope, null);
  function closeProfileTimeline() {
    setProfileTimelineOpen(false);
    requestAnimationFrame(() => profileIdentityRef.current?.focus());
  }
  return { desktopProfileOverview, profileTimelineVisible, mobileSettingsScope, mobileSettingsView, setMobileSettingsView, closeProfileTimeline };
}