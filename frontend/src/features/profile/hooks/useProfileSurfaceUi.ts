import { useEffect } from "react";
import { useScopedState } from "../../../shared/hooks/useScopedState";
import type { MobileProfileSettingsView } from "../components/MobileProfileSettings";
import type { useProfileState } from "./useProfileState";

type State = Pick<ReturnType<typeof useProfileState>, "isProfileDesktop" | "profileTimelineOpen" | "setProfileTimelineOpen" | "profileIdentityRef" | "setProfileComposerOpen" | "setProfileEditorOpen">;

/** Mobile settings belongs to a profile visit, with focus restoration on timeline close. */
export function useProfileSurfaceUi({ state, ownProfileRoute, sessionId }: {
  state: State; ownProfileRoute: boolean; sessionId: string | null;
}) {
  const { isProfileDesktop, profileTimelineOpen, setProfileTimelineOpen, profileIdentityRef, setProfileComposerOpen, setProfileEditorOpen } = state;
  const desktopProfileOverview = ownProfileRoute && isProfileDesktop;
  const profileTimelineVisible = ownProfileRoute && (profileTimelineOpen || desktopProfileOverview);
  useEffect(() => {
    if (!profileTimelineVisible) {
      setProfileComposerOpen(false);
      setProfileEditorOpen(false);
    }
  }, [profileTimelineVisible, setProfileComposerOpen, setProfileEditorOpen]);
  const mobileSettingsScope = profileTimelineVisible && !isProfileDesktop ? sessionId : null;
  const [mobileSettingsView, setMobileSettingsView] = useScopedState<MobileProfileSettingsView>(mobileSettingsScope, null);
  function closeProfileTimeline() {
    setProfileTimelineOpen(false);
    requestAnimationFrame(() => profileIdentityRef.current?.focus());
  }
  return { desktopProfileOverview, profileTimelineVisible, mobileSettingsScope, mobileSettingsView, setMobileSettingsView, closeProfileTimeline };
}