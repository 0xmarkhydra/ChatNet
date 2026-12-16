import { resetFeedCollectionsOnLogout, resetFeedPagingOnLogout } from "../utils/feedLogoutReset";
import { useCallback, useEffect, useRef } from "react";
import { useLatest } from "../../../shared/hooks/useLatest";
import { feedCommentIdFromPath, feedPostIdFromPath } from "../../../shared/utils/feedPostPath";
import type { Tab } from "../../../shared/types/navigation";
import type { FeedFilter } from "../utils/feedFilterRoute";
import type { Post } from "../types";
import { useFeedData } from "./useFeedData";
import { usePostRouteLoad } from "./usePostRouteLoad";
import { useNearbyPosts } from "./useNearbyPosts";
import { useFollowingPosts } from "./useFollowingPosts";
import { useFeedPagingOrchestration } from "./useFeedPagingOrchestration";

type Options = Parameters<typeof useFeedData>[0] & {
  tab: Tab;
  routeLocation: { pathname: string; search: string };
  feedQuery: string;
  feedFilter: FeedFilter;
  searchHasScrolled: boolean;
  setTab: (tab: Tab) => void;
};

/** One owner coordinates Feed data, deep-linked posts, following and pagination. */
export function useFeedDataRuntime({ tab, routeLocation, feedQuery, feedFilter, searchHasScrolled, setTab, ...options }: Options) {
  const data = useFeedData(options);
  const { session, sessionRef, apiFetch, setNotice } = options;
  const { setPosts, savedPostsLoaded, savedPagingError, savedPostsBusy, postsLoadingMore, postsPagingError, hasMoreSavedPosts, hasMorePosts, loadSavedPosts, loadMorePosts } = data;
  const detailCommentId = feedCommentIdFromPath(routeLocation.pathname);
  const routedPostPatchRef = useRef<((id: number, update: (post: Post) => Post) => void) | null>(null);
  const patchRoutedPost = useCallback((id: number, update: (post: Post) => Post) => {
    routedPostPatchRef.current?.(id, update);
  }, []);
  const routedPost = usePostRouteLoad({
    patchRef: routedPostPatchRef,
    sessionId: session?.sessionId ?? null,
    sessionToken: session?.token ?? null,
    sessionRef,
    tab,
    routeSearch: routeLocation.search,
    routePostId: feedPostIdFromPath(routeLocation.pathname),
    detailCommentId,
    request: apiFetch,
    setTab,
    setPosts,
    onError: message => setNotice(message, "error"),
  });

  const followingFeed = useFollowingPosts({
    sessionId: session?.sessionId,
    enabled: tab === "feed" && feedFilter === "following",
    request: apiFetch,
  });
  const nearbyFeed = useNearbyPosts({ sessionId: session?.sessionId, enabled: tab === "feed" && feedFilter === "nearby", request: apiFetch, query: feedQuery });
  const preferenceChanged = useLatest(() => {
    if (!session) return;
    void data.refreshPosts({ replace: true });
    followingFeed.refresh(true);
  });
  useEffect(() => {
    const update = () => preferenceChanged.current();
    window.addEventListener('sovo:topic-preferences-changed',update);
    return () => window.removeEventListener('sovo:topic-preferences-changed',update);
  }, [preferenceChanged]);
  const { feedSearchActive, postSearch, feedInitialLoading, feedLoadingMore, feedPagingError, feedInfiniteScrollRef } =
    useFeedPagingOrchestration({
      tab,
      sessionId: session?.sessionId,
      globalSearch: feedQuery,
      feedFilter,
      request: apiFetch,
      followingFeed,
      nearbyFeed,
      savedPostsLoaded,
      savedPagingError,
      savedPostsBusy,
      postsLoadingMore,
      postsPagingError,
      searchHasScrolled,
      hasMoreSavedPosts,
      hasMorePosts,
      loadSavedPosts,
      loadMorePosts,
    });
  return { ...data, resetCollectionsOnLogout: () => resetFeedCollectionsOnLogout(data), resetPagingOnLogout: () => resetFeedPagingOnLogout(data), detailCommentId, patchRoutedPost, routedPost, followingFeed, nearbyFeed, feedSearchActive, postSearch, feedInitialLoading, feedLoadingMore, feedPagingError, feedInfiniteScrollRef };
}
