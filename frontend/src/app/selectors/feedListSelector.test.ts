import { describe, expect, it } from "vitest";
import type { Post } from "../../features/feed/types";
import { selectDisplayedFeedPosts } from "./feedListSelector";

function post(id: number, createdAt: string, liked = false, likes = 2): Post {
  return { id, author: "alice", content: "", likes, liked, comments: [], createdAt };
}

describe("feed list selection", () => {
  const visible = [post(1, "2026-11-01"), post(2, "2026-11-02")];
  const search = [post(3, "2026-11-03", false, 0)];
  const saved = [post(4, "2026-11-04")];
  const following = [post(5, "2026-11-05", true, 1)];
  const args = { searchActive: false, searchPosts: search, savedPosts: saved, followingPosts: following, visiblePosts: visible, filter: "all", likePreviews: { 3: true, 5: false } };

  it("keeps default and saved feed arrays, and sorts latest without mutating sources", () => {
    expect(selectDisplayedFeedPosts(args)).toBe(visible);
    expect(selectDisplayedFeedPosts({ ...args, filter: "saved" })).toEqual(saved);
    expect(selectDisplayedFeedPosts({ ...args, filter: "latest" }).map(x => x.id)).toEqual([2, 1]);
    expect(visible.map(x => x.id)).toEqual([1, 2]);
  });

  it("applies optimistic like previews to search and following while preserving source objects", () => {
    expect(selectDisplayedFeedPosts({ ...args, searchActive: true })[0]).toMatchObject({ id: 3, liked: true, likes: 1 });
    expect(selectDisplayedFeedPosts({ ...args, filter: "following" })[0]).toMatchObject({ id: 5, liked: false, likes: 0 });
    expect(search[0]?.liked).toBe(false);
    expect(following[0]?.liked).toBe(true);
  });

  it("selects nearby posts through the standard feed with optimistic likes and preserves distance order", () => {
    const nearbyPosts = [post(8, "2026-11-08"), post(7, "2026-11-07")];
    const result = selectDisplayedFeedPosts({ ...args, filter: "nearby", searchActive: true, nearbyPosts, likePreviews: { 8: true } });
    expect(result.map(p => p.id)).toEqual([8, 7]);
    expect(result[0]).toMatchObject({ liked: true, likes: 3 });
    expect(nearbyPosts[0].liked).toBe(false);
  });

  it("previews saved posts with the same immutable count semantics as Feed and Search", () => {
    const savedPost = post(4, "2026-11-04", false, 8);
    const preview = selectDisplayedFeedPosts({ ...args, filter: "saved", savedPosts: [savedPost], likePreviews: { 4: true } });
    expect(preview[0]).toMatchObject({ id: 4, liked: true, likes: 9 });
    expect(savedPost).toMatchObject({ liked: false, likes: 8 });
    expect(selectDisplayedFeedPosts({ ...args, filter: "saved", savedPosts: [savedPost], likePreviews: {} })[0]).toBe(savedPost);
  });

  it("does not double count an unchanged preview and clamps likes at zero", () => {
    const unchanged = selectDisplayedFeedPosts({ ...args, searchActive: true, likePreviews: { 3: false } });
    expect(unchanged[0]?.likes).toBe(0);
    const clamped = selectDisplayedFeedPosts({ ...args, filter: "following", followingPosts: [post(8, "2026-11-05", true, 0)], likePreviews: { 8: false } });
    expect(clamped[0]?.likes).toBe(0);
  });
});