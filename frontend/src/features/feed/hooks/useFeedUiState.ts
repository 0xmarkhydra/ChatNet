import { communityPath, communityId } from '@/shared/utils/communityPath'
import { useCallback, useState, useRef, type Dispatch, type SetStateAction } from "react";
import { useStoryViewerRoute } from "./useStoryViewerRoute";
import { useLocation, useNavigate } from "react-router-dom";
import { feedFilterFromSearch, feedFilterSearch, type FeedFilter } from "../utils/feedFilterRoute";
import { useScopedState } from "../../../shared/hooks/useScopedState";
import type { DiscussionDraft, FeedComment } from "../components/FeedDiscussion";
import type { Tab } from "../../../shared/types/navigation";
import type { CommentSortOrder, Post, StoryDraft } from "../types";

export type UseFeedUiStateDeps = {
  tab: Tab;
  sessionId: string;
};

export function useFeedUiState({
  tab, sessionId,
}: UseFeedUiStateDeps) {
  const location = useLocation();
  const navigate = useNavigate();
  const params = new URLSearchParams(location.search);
  const board = tab === 'discover' && params.get('tab') === 'communities' ? communityId(params.get('community')) : undefined;
  const feedCommunitiesOpen = tab === "feed" && params.has("community");
  const openCommunity = (id?: number) => navigate(communityPath(id, true));
  const setFeedCommunitiesOpen: Dispatch<SetStateAction<boolean>> = next => {
    const value = typeof next === 'function' ? next(feedCommunitiesOpen) : next;
    if (value) navigate(communityPath());
    else if (feedCommunitiesOpen) navigate('/', { replace: true });
  };
  const feedFilter = tab === "feed" ? feedFilterFromSearch(location.search) : "all";
  // The URL is authoritative: Back/Forward and reload restore the selected tab.
  const setFeedFilter: Dispatch<SetStateAction<FeedFilter>> = useCallback((next) => {
    const value = typeof next === "function" ? next(feedFilter) : next;
    const pathname = tab === "feed" ? location.pathname : "/feed";
    const search = feedFilterSearch(tab === "feed" ? location.search : "", value);
    if (pathname === location.pathname && search === location.search) return;
    // If invoked from another page (Saved shortcut), replace the just-opened
    // Feed entry rather than adding an intermediate /feed history entry.
    navigate({ pathname, search }, { replace: tab !== "feed" });
  }, [feedFilter, tab, location.pathname, location.search, navigate]);
  // Ephemeral composer and check-in UI belongs to this tab visit. Scoped setters
  // also reject late callbacks from a previous visit, including feed → other → feed.
  const [feedComposerOpen, setFeedComposerOpen] = useScopedState(tab, false);
  const [feedCheckInOpen, setFeedCheckInOpen] = useScopedState(tab, false);
  const [feedCheckInLocation, setFeedCheckInLocation] = useScopedState(tab, "");
  const [storyDraft, setStoryDraft] = useScopedState<StoryDraft | null>(sessionId, null);
  const [communityPosts, setCommunityPosts] = useScopedState<Post[]>(JSON.stringify([sessionId, board]), []);
  const postComposerRef = useRef<HTMLTextAreaElement>(null);
  const feedAlbumInputRef = useRef<HTMLInputElement>(null);
  const feedViewRef = useRef<HTMLDivElement>(null);
  const [searchHasScrolled, setSearchHasScrolled] = useState(false);
  const [activePostId, setActivePostId] = useState<number | null>(null);
  const [commentSortOrder, setCommentSortOrder] = useState<CommentSortOrder>('newest');
  const { activeStoryId, setActiveStoryId, isStoryReply, openStoryReply } = useStoryViewerRoute();
  const [storyBusy, setStoryBusy] = useScopedState(sessionId, false);
  const [commentEditors, setCommentEditors] = useScopedState<Record<number, DiscussionDraft>>(sessionId, {});
  const [pendingPost, setPendingPost] = useScopedState<Post | null>(sessionId, null);
  const [pendingComments, setPendingComments] = useScopedState<Record<number, FeedComment>>(sessionId, {});
  const [likePreviews, setLikePreviews] = useScopedState<Record<number, boolean>>(sessionId, {});

  return {
    activePostId,
    activeStoryId,
    isStoryReply,
    openStoryReply,
    commentEditors,
    commentSortOrder,
    communityPosts,
    setCommunityPosts,
    postComposerRef,
    feedAlbumInputRef,
    feedCheckInLocation,
    feedCheckInOpen,
    feedCommunitiesOpen,
    openCommunity,
    feedComposerOpen,
    feedFilter,
    feedViewRef,
    likePreviews,
    pendingComments,
    pendingPost,
    searchHasScrolled,
    setActivePostId,
    setActiveStoryId,
    setCommentEditors,
    setCommentSortOrder,
    setFeedCheckInLocation,
    setFeedCheckInOpen,
    setFeedCommunitiesOpen,
    setFeedComposerOpen,
    setFeedFilter,
    setLikePreviews,
    setPendingComments,
    setPendingPost,
    setSearchHasScrolled,
    setStoryBusy,
    setStoryDraft,
    storyBusy,
    storyDraft,
  };
}