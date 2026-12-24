import { expect, it, vi } from "vitest";
import type { ComponentProps, ReactElement } from "react";
import FeedPostCard from "./FeedPostCard";
import { FeedDiscussionPresenter } from "./createFeedDiscussionPresenter";
import { createFeedSurfacePresentation } from "./createFeedSurfacePresentation";
import type { Post } from "../types";

it("preserves card and discussion keys, detail navigation and source-specific repost refresh", () => {
  const own: Post = { id: 7, author: "me", content: "", comments: [], createdAt: "", likes: 0, liked: false };
  const other: Post = { ...own, id: 8, author: "peer" };
  const calls: string[] = [];
  const options: Parameters<typeof createFeedSurfacePresentation>[0] = {
    ui: { commentSortOrder: "newest", pendingComments: {}, commentEditors: {}, setCommentEditors: vi.fn(), likePreviews: {}, feedFilter: "following" },
    data: { refreshPosts: async () => { calls.push("posts"); }, followingFeed: { refresh: () => { calls.push("following"); } }, postSearch: { retry: () => { calls.push("search"); } }, feedSearchActive: true },
    mutations: {
      addComment: vi.fn(), manageFeedComment: vi.fn(), reportFeedComment: vi.fn(), setCommentLike: vi.fn(), openFeedCommentDetail: vi.fn(),
      syncFeedPost: vi.fn(), removeFeedPost: vi.fn(), like: vi.fn(), openEditPost: vi.fn(),
      replaceFeedPostDetails: () => "/feed", openFeedCommentThread: vi.fn(), loadProfilePosts: async () => { calls.push("profile"); },
    },
    session: { sessionId: "A", token: "token", user: { id: 1, username: "me", displayName: "Me", email: "" } },
    name: "me", profileTimelineVisible: true, api: "", apiFetch: vi.fn(), setNotice: vi.fn(),
    targetLanguage: "", translationPreferencesLoaded: false, uploadMediaFiles: vi.fn(),
    friends: [], openVisitor: vi.fn(), onShareToChat: vi.fn(), onReactionUsers: vi.fn(),
  };
  const presentation = createFeedSurfacePresentation(options);
  const rendered = presentation.renderPosts([own, other]) as ReactElement<ComponentProps<typeof FeedPostCard>>[];
  expect(rendered.map(item => item.key)).toEqual(["7", "8"]);
  const discussion = rendered[0].props.discussion as ReactElement<ComponentProps<typeof FeedDiscussionPresenter>>;
  expect(discussion.type).toBe(FeedDiscussionPresenter);
  expect(discussion.key).toBe("7");
  const file = { name: "comment.png" } as File;
  void discussion.props.options.uploadCommentMedia?.(file);
  expect(options.uploadMediaFiles).toHaveBeenCalledWith([file], "feed");
  expect(rendered[1].props.discussion).toBeUndefined();
  presentation.openPostDetailProfile("peer");
  expect(options.openVisitor).toHaveBeenCalledWith("peer", "/feed");
  rendered[0].props.onRepostChanged?.();
  expect(calls).toEqual(["posts", "following", "search", "profile"]);
  calls.length = 0;
  createFeedSurfacePresentation({ ...options, profileTimelineVisible: false }).refreshAfterRepost();
  expect(calls).toEqual(["posts", "following", "search"]);
  calls.length = 0;
  createFeedSurfacePresentation({ ...options, ui: { ...options.ui, feedFilter: "all" }, profileTimelineVisible: false }).refreshAfterRepost();
  expect(calls).toEqual(["posts", "following", "search"]);
});