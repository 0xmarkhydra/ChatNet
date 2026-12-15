import { useMemo } from "react";
import type { Post } from "../types";
import type { Tab } from "../../../shared/types/navigation";
import { feedPostIdFromPath } from "../../../shared/utils/feedPostPath";
import { applyPostLikePreview, applyPostLikePreviews } from "../utils/applyPostLikePreviews";
import { useRoutedPostMedia } from "../components/PostMediaRouteProvider";

/** Preserve source precedence and canonical comment routes while rendering optimistic post state. */
export function useFeedPostSurface({ posts, profilePosts, likePreviews, tab, pathname, search, activePostId, detailCommentId, routedPost, savedPosts, searchPosts, followingPosts }: {
  posts: Post[]; profilePosts: Post[]; likePreviews: Record<number, boolean>;
  tab: Tab; pathname: string; search: string; activePostId: number | null;
  detailCommentId: number | null; routedPost: Post | null; savedPosts: Post[];
  searchPosts: Post[]; followingPosts: Post[];
}) {
  // Message updates should not rebuild the feed previews, and unrelated shell
  // state changes should not remap every visible message in a long conversation.
  const visiblePosts = useMemo(
    () => applyPostLikePreviews(posts, likePreviews),
    [posts, likePreviews],
  );
  const visibleProfilePosts = useMemo(
    () => applyPostLikePreviews(profilePosts, likePreviews),
    [profilePosts, likePreviews],
  );
  // Shared links are routed, while opening a card in the feed is local UI state.
  const feedRoutePostId = feedPostIdFromPath(pathname)
    ?? Number(new URLSearchParams(search).get("post"));
  const visibleActivePostId = tab === "feed" && Number.isSafeInteger(feedRoutePostId) && feedRoutePostId > 0
    ? feedRoutePostId
    : activePostId;
  const selectedFeedPost = useMemo(() => {
    if (!visibleActivePostId) return null;
    if (detailCommentId !== null) return routedPost?.id === visibleActivePostId ? routedPost : null;
    const matches = (item: Post) => item.id === visibleActivePostId;
    return profilePosts.find(matches) ?? posts.find(matches) ?? savedPosts.find(matches)
      ?? searchPosts.find(matches) ?? followingPosts.find(matches)
      ?? (routedPost?.id === visibleActivePostId ? routedPost : null);
  }, [visibleActivePostId, detailCommentId, routedPost, profilePosts, posts, savedPosts, searchPosts, followingPosts]);
  const selectedLikePreview = selectedFeedPost ? likePreviews[selectedFeedPost.id] : undefined;
  const activePost = useMemo(
    () => selectedFeedPost ? applyPostLikePreview(selectedFeedPost, selectedLikePreview) : null,
    [selectedFeedPost, selectedLikePreview],
  );
  useRoutedPostMedia({ activePost, routedPost, feedRoutePostId, isFeed: tab === "feed" });

  return { visiblePosts, visibleProfilePosts, feedRoutePostId, activePost };
}
