// @vitest-environment jsdom
import { act } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import { useFeedPostSurface } from "./useFeedPostSurface";
import type { Post } from "../types";

const { routeMedia } = vi.hoisted(() => ({ routeMedia: vi.fn() }));
vi.mock("../components/PostMediaRouteProvider", () => ({ useRoutedPostMedia: routeMedia }));

it("prefers canonical route and waits for routed comment detail while preserving optimistic likes", () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const root = createRoot(document.createElement("div"));
  const post = { id: 7, content: "feed", liked: false, likes: 3 } as Post;
  const profile = { ...post, content: "profile" };
  const detail = { ...post, content: "detail", comments: [] };
  let result!: ReturnType<typeof useFeedPostSurface>;
  const initial: Parameters<typeof useFeedPostSurface>[0] = {
    posts: [post], profilePosts: [profile], likePreviews: { 7: true }, tab: "feed",
    pathname: "/feed/posts/7", search: "?post=8", activePostId: 8, detailCommentId: null,
    routedPost: null, savedPosts: [], searchPosts: [], followingPosts: [],
  };
  function Probe({ props }: { props: typeof initial }) { result = useFeedPostSurface(props); return null; }
  const render = (props: Partial<typeof initial>) => act(() => root.render(<Probe props={{ ...initial, ...props }} />));
  try {
    render({});
    expect(result.feedRoutePostId).toBe(7);
    expect(result.activePost).toMatchObject({ id: 7, content: "profile", liked: true, likes: 4 });
    expect(result.visiblePosts[0].likes).toBe(4);
    render({ detailCommentId: 12 });
    expect(result.activePost).toBeNull();
    render({ detailCommentId: 12, routedPost: detail });
    expect(result.activePost).toMatchObject({ content: "detail", likes: 4 });
    expect(routeMedia).toHaveBeenLastCalledWith(expect.objectContaining({ activePost: result.activePost, feedRoutePostId: 7, isFeed: true }));
    render({ tab: "profile", activePostId: null });
    expect(result.activePost).toBeNull();
    expect(post.likes).toBe(3);
  } finally { act(() => root.unmount()); vi.clearAllMocks(); vi.unstubAllGlobals(); }
});
