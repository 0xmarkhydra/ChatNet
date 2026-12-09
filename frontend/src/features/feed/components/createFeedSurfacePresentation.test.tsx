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
    discussionOptions: {
      sessionId: "A", sortOrder: "newest", pendingComments: {}, commentEditors: {}, setCommentEditors: vi.fn(),
      api: "", token: "token", targetLanguage: "", translationPreferencesLoaded: false,
      currentUser: "me", addComment: vi.fn(), manageFeedComment: vi.fn(), reportFeedComment: vi.fn(), setCommentLike: vi.fn(),
    },
    card: {
      name: "me", apiFetch: vi.fn(), syncFeedPost: vi.fn(), removeFeedPost: vi.fn(),
      setNotice: vi.fn(), token: "token", translationPreferencesLoaded: false, targetLanguage: "", likePreviews: {}, like: vi.fn(),
    },
    friends: [], openVisitor: vi.fn(), replaceFeedPostDetails: () => "/feed",
    openFeedCommentThread: vi.fn(), onReactionUsers: vi.fn(),
    refreshPosts: async () => { calls.push("posts"); },
    refreshFollowing: () => { calls.push("following"); }, retrySearch: () => { calls.push("search"); },
    loadProfilePosts: async () => { calls.push("profile"); }, tab: "profile", feedFilter: "following", feedSearchActive: true,
  };
  const presentation = createFeedSurfacePresentation(options);
  const rendered = presentation.renderPosts([own, other]) as ReactElement<ComponentProps<typeof FeedPostCard>>[];
  expect(rendered.map(item => item.key)).toEqual(["7", "8"]);
  const discussion = rendered[0].props.discussion as ReactElement<ComponentProps<typeof FeedDiscussionPresenter>>;
  expect(discussion.type).toBe(FeedDiscussionPresenter);
  expect(discussion.key).toBe("7");
  expect(rendered[1].props.discussion).toBeUndefined();
  presentation.openPostDetailProfile("peer");
  expect(options.openVisitor).toHaveBeenCalledWith("peer", "/feed");
  rendered[0].props.onRepostChanged?.();
  expect(calls).toEqual(["posts", "following", "search", "profile"]);
});
