import { useContext } from "react";
import { SessionContext } from "../../shared/context/SessionContext";
import { StoryNavigationContext } from "../../features/feed/hooks/useStoryViewerRoute";
import { profilePath, profileSubpathFromPath, profileUsernameFromPath } from "../../shared/utils/profilePath";
import { Outlet, useOutletContext, useParams, useLocation, Navigate } from "react-router-dom";
import NotFoundPage from "./NotFoundPage";
import PageRoute from "./PageRoute";
import type { AppPageContext } from "./routePageContext";
import { chatConversationIdFromPath, feedPostIdFromPath } from "./routes";

/**
 * Forward the existing page context; no extra DOM wrapper and no new state.
 * Keeping these URL guards outside RouteTree makes its responsibility declarative.
 */
export function FeatureRouteLayout() {
  const page = useOutletContext<AppPageContext>();
  return <Outlet context={page} />;
}

const settingsSections = new Set([
  "account", "privacy", "security", "notifications", "language",
  "messages", "appearance", "storage", "devices",
]);

export function SettingsSectionPage() {
  const { section } = useParams();
  return section && settingsSections.has(section) ? <PageRoute page="profile" /> : <NotFoundPage />;
}

export function FeedPostPage() {
  const { pathname } = useLocation();
  return feedPostIdFromPath(pathname) !== null
    ? <PageRoute page="feed" /> : <NotFoundPage />;
}

/** Canonicalize only the visible URL; never redirect a synthetic overlay background. */
export function VisitorProfilePage() {
  const location = useLocation();
  const actual = useContext(StoryNavigationContext)?.location ?? location;
  const session = useContext(SessionContext)?.session;
  const username = profileUsernameFromPath(location.pathname);
  if (!username) return <NotFoundPage />;
  const canonical = profilePath(username, profileSubpathFromPath(location.pathname));
  if (session && actual.pathname === location.pathname && canonical !== location.pathname) {
    return <Navigate to={{ pathname: canonical, search: location.search, hash: location.hash }} state={location.state} replace />;
  }
  return <PageRoute page="profile" />;
}

export function OwnProfilePage() {
  const location = useLocation();
  const actual = useContext(StoryNavigationContext)?.location ?? location;
  const session = useContext(SessionContext)?.session;
  if (session && actual.pathname === location.pathname) {
    return <Navigate to={{ pathname: profilePath(session.user.username), search: location.search, hash: location.hash }} state={location.state} replace />;
  }
  return <PageRoute page="profile" />;
}

export function ChatConversationPage() {
  const { conversationId } = useParams();
  return conversationId && chatConversationIdFromPath(`/chat/${conversationId}`) !== null
    ? <PageRoute page="chat" /> : <NotFoundPage />;
}