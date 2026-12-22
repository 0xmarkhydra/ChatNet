import type { Post } from "../../features/feed/types";
import { applyPostLikePreviews } from "../applyPostLikePreviews";

type FeedFilter = "latest" | "saved" | "following" | string;

/** Keep feed source selection and optimistic like preview semantics independent from App Shell. */
export function selectDisplayedFeedPosts(args: {
  searchActive: boolean;
  searchPosts: Post[];
  savedPosts: Post[];
  followingPosts: Post[];
  nearbyPosts?: Post[];
  visiblePosts: Post[];
  filter: FeedFilter;
  likePreviews: Readonly<Record<number, boolean>>;
}): Post[] {
  const { searchActive, searchPosts, savedPosts, followingPosts, visiblePosts, filter, likePreviews } = args;

  if (filter === "nearby") return applyPostLikePreviews(args.nearbyPosts ?? [], likePreviews);
  if (searchActive) return applyPostLikePreviews(searchPosts, likePreviews);
  if (filter === "saved") return applyPostLikePreviews(savedPosts, likePreviews);
  if (filter === "following") return applyPostLikePreviews(followingPosts, likePreviews);
  if (filter === "latest") {
    return [...visiblePosts].sort((a, b) =>
      Date.parse(b.createdAt) - Date.parse(a.createdAt) || b.id - a.id);
  }
  // For You is already ranked by the backend. Preserve the response order.
  return visiblePosts;
}
