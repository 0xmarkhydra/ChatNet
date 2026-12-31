import { usePostMediaRoute } from "../../features/feed/components/PostMediaRouteProvider";
import { storyBackground, highlightFromPath, storyIdFromPath, StoryNavigationContext } from "../../features/feed/hooks/useStoryViewerRoute";
import { storyCreationBackground } from "../../features/feed/hooks/useStoryCreationRoute";
import LegacyHomeRedirect from "./LegacyHomeRedirect";
import NotFoundPage from "./NotFoundPage";
import InstallPage from "../../features/pwa/components/InstallPage";
import type { ReactNode } from "react";
import PageRoute from "./PageRoute";
import { ChatConversationPage, FeatureRouteLayout, SettingsSectionPage, VisitorProfilePage, OwnProfilePage } from "./FeatureRoutePages";
import { Navigate, Route, Routes, useLocation, useNavigate } from "react-router-dom";
import { ROUTE, TAB_PATH, visitorProfilePath } from "./routes";

export function AppRouteTree({ children }: { children: ReactNode }) {
  const { background } = usePostMediaRoute();
  const location = useLocation();
  const navigate = useNavigate();
  const highlight = highlightFromPath(location.pathname);
  const highlightProfile = highlight ? { ...location, pathname: visitorProfilePath(highlight.username), search: '', hash: '', state: null } : undefined;
  // Always supply a location: React Router otherwise adds/removes its location
  // context provider when an overlay opens/closes, remounting the route tree.
  return (
    <StoryNavigationContext.Provider value={{ location, navigate }}>
    <Routes location={background ?? storyCreationBackground(location) ?? storyBackground(location) ?? highlightProfile ?? location}>
      <Route path="/cai-app" element={<InstallPage />} />
      <Route path="/" element={<>{children}</>}>
        <Route index element={<LegacyHomeRedirect />} />
        <Route path={TAB_PATH.chat.slice(1)} element={<FeatureRouteLayout />}>
          <Route index element={<PageRoute page="chat" />} />
          <Route path=":conversationId" element={<ChatConversationPage />} />
          <Route path="*" element={<NotFoundPage />} />
        </Route>
        <Route path={TAB_PATH.contacts.slice(1)} element={<FeatureRouteLayout />}>
          <Route index element={<PageRoute page="contacts" />} />
          <Route path="directory" element={<PageRoute page="contacts" />} />
          <Route path="overview" element={<PageRoute page="contacts" />} />
          <Route path="groups" element={<PageRoute page="contacts" />} />
          <Route path="requests" element={<PageRoute page="contacts" />} />
          <Route path="calls" element={<PageRoute page="contacts" />} />
          <Route path="translation" element={<PageRoute page="contacts" />} />
          <Route path="interpretation" element={<PageRoute page="contacts" />} />
          <Route path="*" element={<NotFoundPage />} />
        </Route>
        <Route path=":username/post/:postId" element={<LegacyHomeRedirect />} />
        <Route path=":username/post/:postId/comment/:commentId" element={<LegacyHomeRedirect />} />
        <Route path=":username/post/:postId/media" element={<LegacyHomeRedirect />} />
        <Route path="feed" element={<LegacyHomeRedirect />} />
        <Route path="feed/posts/:postId" element={<LegacyHomeRedirect />} />
        <Route path="feed/posts/:postId/comment/:commentId" element={<LegacyHomeRedirect />} />
        <Route path="feed/posts/:postId/media" element={<LegacyHomeRedirect />} />
        <Route path="stories/:storyId" element={storyIdFromPath(location.pathname) !== null ? <PageRoute page="feed" /> : <NotFoundPage />} />
        <Route path="stories/create" element={<PageRoute page="feed" />} />
        <Route path="stories/create/media" element={<PageRoute page="feed" />} />
        <Route path="stories/create/text" element={<PageRoute page="feed" />} />
        <Route path="feed/*" element={<NotFoundPage />} />
        <Route path={TAB_PATH.profile.slice(1)} element={<FeatureRouteLayout />}>
          <Route index element={<OwnProfilePage />} />
          <Route path="*" element={<NotFoundPage />} />
        </Route>
        <Route path={ROUTE.settings.slice(1)} element={<FeatureRouteLayout />}>
          <Route index element={<PageRoute page="profile" />} />
          <Route path=":section" element={<SettingsSectionPage />} />
          <Route path="*" element={<NotFoundPage />} />
        </Route>
        <Route path={ROUTE.calls.slice(1)} element={<FeatureRouteLayout />}>
          <Route index element={<Navigate to="/contacts/calls" replace />} />
          <Route path="history" element={<Navigate to="/contacts/calls" replace />} />
          <Route path="directory" element={<Navigate to="/contacts" replace />} />
          <Route path="translation" element={<Navigate to="/contacts/translation" replace />} />
          <Route path="*" element={<NotFoundPage />} />
        </Route>
        <Route path="users" element={<FeatureRouteLayout />}>
          <Route index element={<NotFoundPage />} />
          <Route path=":username" element={<VisitorProfilePage />} />
          <Route path=":username/*" element={<VisitorProfilePage />} />
          <Route path="*" element={<NotFoundPage />} />
        </Route>
        <Route path={ROUTE.search.slice(1)} element={<PageRoute page="search" />} />
        <Route path={TAB_PATH.travel.slice(1)} element={<PageRoute page="travel" />} />
        <Route path={TAB_PATH.discover.slice(1)} element={<PageRoute page="discover" />} />
        <Route path={TAB_PATH.market.slice(1)} element={<PageRoute page="market" />} />
        <Route path={TAB_PATH.notifications.slice(1)} element={<PageRoute page="notifications" />} />
        <Route path=":username" element={<VisitorProfilePage />} />
        <Route path=":username/*" element={<VisitorProfilePage />} />
        <Route path="*" element={<NotFoundPage />} />
      </Route>
    </Routes>
    </StoryNavigationContext.Provider>
  );
}
