import { useCallback, useEffect } from "react";
import { useLocation, useNavigate } from "react-router-dom";
import { profilePath, profileSubpathFromPath, profileUsernameFromPath, type ProfileSubpath } from "../../../shared/utils/profilePath";
import type { MobileProfileSettingsView } from "../components/MobileProfileSettings";
import type { useProfileState } from "./useProfileState";

type State = Pick<ReturnType<typeof useProfileState>, "isProfileDesktop" | "profileTimelineOpen" | "setProfileTimelineOpen" | "profileIdentityRef" | "setProfileComposerOpen" | "setProfileEditorOpen">;

const VIEW_SUBPATH: Record<Exclude<MobileProfileSettingsView, null>, ProfileSubpath> = {
  menu: "settings", edit: "settings/edit", "edit-from-menu": "settings/edit", privacy: "settings/privacy", blocked: "settings/blocked",
};
const VIEW_DEPTH = (view: MobileProfileSettingsView) => (view === null ? 0 : view === "menu" ? 1 : 2);

function settingsViewFromLocation(pathname: string, state: unknown): MobileProfileSettingsView {
  switch (profileSubpathFromPath(pathname)) {
    case "settings": return "menu";
    case "settings/edit": return (state as { editFromProfile?: boolean } | null)?.editFromProfile ? "edit" : "edit-from-menu";
    case "settings/privacy": return "privacy";
    case "settings/blocked": return "blocked";
    default: return null;
  }
}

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
  const { pathname, search, hash, state: routeState } = useLocation();
  const navigate = useNavigate();
  const mobileSettingsView = mobileSettingsScope ? settingsViewFromLocation(pathname, routeState) : null;
  const setMobileSettingsView = useCallback((next: MobileProfileSettingsView) => {
    const username = profileUsernameFromPath(pathname);
    if (!username || next === settingsViewFromLocation(pathname, routeState)) return;
    const target = profilePath(username, next && VIEW_SUBPATH[next]);
    const current = settingsViewFromLocation(pathname, routeState);
    const flow = routeState as { settingsPrev?: MobileProfileSettingsView; settingsFlow?: boolean } | null;
    // Going back to the screen we came from pops the entry; a deep link has none to pop.
    if (flow?.settingsFlow && flow.settingsPrev === next) { navigate(-1); return; }
    navigate({ pathname: target, search, hash }, {
      replace: VIEW_DEPTH(next) < VIEW_DEPTH(current),
      state: { ...(routeState as object | null), settingsFlow: true, settingsPrev: current, editFromProfile: next === "edit" },
    });
  }, [pathname, search, hash, routeState, navigate]);
  function closeProfileTimeline() {
    setProfileTimelineOpen(false);
    requestAnimationFrame(() => profileIdentityRef.current?.focus());
  }
  return { desktopProfileOverview, profileTimelineVisible, mobileSettingsScope, mobileSettingsView, setMobileSettingsView, closeProfileTimeline };
}