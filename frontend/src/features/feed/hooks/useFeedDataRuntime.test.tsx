// @vitest-environment jsdom
import { act } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import { useFeedData } from "./useFeedData";
import { usePostRouteLoad } from "./usePostRouteLoad";
import { useFollowingPosts } from "./useFollowingPosts";
import { useFeedPagingOrchestration } from "./useFeedPagingOrchestration";
import { useFeedDataRuntime } from "./useFeedDataRuntime";
import { feedCommentPath } from "../../../shared/utils/feedPostPath";

vi.mock("./useFeedData", () => ({ useFeedData: vi.fn() }));
vi.mock("./usePostRouteLoad", () => ({ usePostRouteLoad: vi.fn() }));
vi.mock("./useFollowingPosts", () => ({ useFollowingPosts: vi.fn() }));
vi.mock("./useFeedPagingOrchestration", () => ({ useFeedPagingOrchestration: vi.fn() }));

it("shares the feed cache and stable routed patch with route, following and paging owners", () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const root = createRoot(document.createElement("div"));
  const data = { setPosts: vi.fn(), loadSavedPosts: vi.fn(), loadMorePosts: vi.fn(), savedPostsLoaded: false, hasMorePosts: true } as unknown as ReturnType<typeof useFeedData>;
  const following = { posts: [] } as unknown as ReturnType<typeof useFollowingPosts>;
  const patch = vi.fn();
  vi.mocked(useFeedData).mockReturnValue(data);
  vi.mocked(useFollowingPosts).mockReturnValue(following);
  vi.mocked(usePostRouteLoad).mockImplementation(options => { if (options.patchRef) options.patchRef.current = patch; return null; });
  vi.mocked(useFeedPagingOrchestration).mockReturnValue({} as ReturnType<typeof useFeedPagingOrchestration>);
  const options: Parameters<typeof useFeedDataRuntime>[0] = {
    session: null, sessionRef: { current: null }, apiFetch: vi.fn(), setStatus: vi.fn(), setNotice: vi.fn(),
    actionLocks: { current: new Set<string>() }, setActivePostId: vi.fn(), tab: "feed",
    routeLocation: { pathname: feedCommentPath(7, 12, "peer"), search: "" },
    feedQuery: "travel", feedFilter: "following", searchHasScrolled: false, setTab: vi.fn(),
  };
  let result!: ReturnType<typeof useFeedDataRuntime>;
  function Probe() { result = useFeedDataRuntime(options); return null; }
  try {
    act(() => root.render(<Probe />));
    expect(vi.mocked(usePostRouteLoad)).toHaveBeenCalledWith(expect.objectContaining({ routePostId: 7, detailCommentId: 12, setPosts: data.setPosts }));
    expect(vi.mocked(useFollowingPosts)).toHaveBeenCalledWith(expect.objectContaining({ enabled: true, request: options.apiFetch }));
    expect(vi.mocked(useFeedPagingOrchestration)).toHaveBeenCalledWith(expect.objectContaining({ followingFeed: following, globalSearch: "travel", loadMorePosts: data.loadMorePosts, loadSavedPosts: data.loadSavedPosts }));
    const update = vi.fn();
    const firstPatch = result.patchRoutedPost;
    firstPatch(7, update);
    expect(patch).toHaveBeenCalledWith(7, update);
    act(() => root.render(<Probe />));
    expect(result.patchRoutedPost).toBe(firstPatch);
  } finally { act(() => root.unmount()); vi.clearAllMocks(); vi.unstubAllGlobals(); }
});
