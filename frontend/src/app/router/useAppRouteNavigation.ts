import { useLatest } from "../../shared/hooks/useLatest";
import type { Session } from "../../shared/types/session";
import { StoryNavigationContext } from "../../features/feed/hooks/useStoryViewerRoute";
import { SessionContext } from "../../shared/context/SessionContext";
import { profileSubpathFromPath, profileUsernameFromPath, visitorUsernameForSession } from "../../shared/utils/profilePath";
import { useContext, useCallback, type Dispatch, type SetStateAction } from "react";
import { useLocation, useNavigate } from "react-router-dom";
import type { Tab } from "../../shared/types/navigation";
import { ROUTE, TAB_PATH, tabFromPath, visitorProfilePath } from "./routes";

type ContactsScreen = "overview" | "directory" | "invitations";

/** Resolve return locations without leaving the app or accepting malformed paths. */
export function visitorReturnPath(value: unknown): string {
  if (typeof value !== "string" || !value.startsWith("/") || value.startsWith("//")
    || /[\\\u0000-\u001f\u007f]/.test(value)) return TAB_PATH.profile;
  return value;
}

/** URL-owned navigation state; business and session state remain in the app shell. */
export function useAppRouteNavigation(saveSession?: (next: Session) => void) {
  const identity = useContext(SessionContext);
  const ownUsername = identity?.session.user.username;
  const ownProfilePath = ownUsername ? visitorProfilePath(ownUsername) : TAB_PATH.profile;
  const location = useLocation();
  const navigate = useNavigate();
  const actual = useContext(StoryNavigationContext) ?? { location, navigate };
  const actualRoute = useLatest(actual);
  const sessionRef = identity?.sessionRef;
  function saveProfileSession(next: Session) {
    const previous = sessionRef?.current;
    const { location: current, navigate: replace } = actualRoute.current;
    saveSession?.(next);
    if (!previous || previous.sessionId !== next.sessionId || previous.user.id !== next.user.id ||
      previous.user.username === next.user.username ||
      profileUsernameFromPath(current.pathname)?.toLowerCase() !== previous.user.username.toLowerCase()) return;
    replace({ pathname: visitorProfilePath(next.user.username, profileSubpathFromPath(current.pathname)), search: current.search, hash: current.hash }, { replace: true, state: current.state });
  }
  const tab = tabFromPath(location.pathname, new URLSearchParams(location.search).get("tab"));
  const setTab: Dispatch<SetStateAction<Tab>> = useCallback((next) => {
    const nextTab = typeof next === "function" ? next(tab) : next;
    const path = nextTab === "profile" ? ownProfilePath : TAB_PATH[nextTab];
    if (path !== location.pathname) navigate(path);
  }, [tab, ownProfilePath, location.pathname, navigate]);

  const contactsScreen: ContactsScreen =
    location.pathname === "/contacts/requests" ? "invitations"
      : location.pathname === "/contacts/overview" ? "overview" : "directory";
  const setContactsScreen: Dispatch<SetStateAction<ContactsScreen>> = useCallback((next) => {
    const screen = typeof next === "function" ? next(contactsScreen) : next;
    const path = screen === "invitations" ? "/contacts/requests"
      : screen === "overview" ? "/contacts/overview" : TAB_PATH.contacts;
    if (location.pathname !== path) navigate(path);
  }, [contactsScreen, location.pathname, navigate]);

  const desktopProfileSettings = location.pathname === ROUTE.settings
    || location.pathname.startsWith(`${ROUTE.settings}/`);
  const setDesktopProfileSettings: Dispatch<SetStateAction<boolean>> = useCallback((next) => {
    const open = typeof next === "function" ? next(desktopProfileSettings) : next;
    if (open && !desktopProfileSettings) navigate(ROUTE.settings);
    if (!open && desktopProfileSettings) navigate(ownProfilePath);
  }, [desktopProfileSettings, ownProfilePath, navigate]);

  const visitorUsername = visitorUsernameForSession(location.pathname, ownUsername);
  const ownProfileRoute = /^\/profile\/?$/i.test(location.pathname) ||
    (profileUsernameFromPath(location.pathname) !== null && visitorUsername === null);
  const openVisitorProfile = useCallback((username: string, returnTo?: string) => {
    const path = visitorProfilePath(username);
    if (location.pathname === path) return;
    navigate(path, {
      state: { visitorReturnTo: visitorReturnPath(returnTo ?? (location.pathname + location.search + location.hash)) },
    });
  }, [location.pathname, location.search, location.hash, navigate]);
  const closeVisitor = useCallback(() => {
    navigate(visitorReturnPath(location.state?.visitorReturnTo), { replace: true });
  }, [location.state, navigate]);

  return {
    tab, setTab, contactsScreen, setContactsScreen,
    desktopProfileSettings, setDesktopProfileSettings,
    visitorUsername, openVisitorProfile, closeVisitor, ownProfileRoute, saveProfileSession,
  };
}