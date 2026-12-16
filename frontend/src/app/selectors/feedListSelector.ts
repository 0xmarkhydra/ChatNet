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
  // Server-assigned slots preserve page order even if a later page scores higher.
  if (visiblePosts.some(post => post.recommendationOrder !== undefined)) {
    return [...visiblePosts].sort((a, b) =>
      (b.recommendationOrder ?? b.id) - (a.recommendationOrder ?? a.id) || b.id - a.id)
  }
  // Compatibility with servers that only return a score.
  if (!visiblePosts.some(post => typeof post.recommendationScore === 'number')) return visiblePosts;
  return [...visiblePosts].sort((a, b) => (b.recommendationScore ?? 0) - (a.recommendationScore ?? 0) || b.id - a.id);
}
