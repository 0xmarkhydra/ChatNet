// @vitest-environment jsdom
import { act, useState, type ReactElement } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import type { FeedSectionProps } from "../../features/feed/components/FeedSection";
import type { FeedPostDetailProps } from "../../features/feed/components/FeedPostDetail";
import type CommunitySuggestions from "../../features/discover/components/CommunitySuggestions";
import type { ComponentProps } from "react";
import type { Post } from "../../features/feed/types";
import type { Conversation } from "../../features/chat/types";
import { createFeedPagePresentation } from "./createFeedPagePresentation";

vi.mock("../../features/feed/components/FeedSection", () => ({
  default: function FeedMock({ hidden }: FeedSectionProps) {
    const [count, setCount] = useState(0);
    return <button data-testid="feed" hidden={hidden} onClick={() => setCount(value => value + 1)}>{count}</button>;
  },
}));
vi.mock("../../features/feed/components/FeedPostDetail", () => ({ default: () => null }));
vi.mock("../../features/discover/components/CommunitySuggestions", () => ({ default: () => null }));
// The existing binding factory has its own coverage. Here only exercise route composition.
vi.mock("../../features/feed/components/createFeedSectionBindings", () => ({ createFeedSectionBindings: vi.fn(() => ({})) }));

type Options = Parameters<typeof createFeedPagePresentation>[0];
const post: Post = { id: 7, author: "alice", content: "", likes: 2, liked: false, comments: [], createdAt: "2026-12-01" };
function conversation(id: number, name: string, type: Conversation["type"] = "group"): Conversation {
  return { id, name, type, memberCount: 2, unreadCount: 0, lastMessage: "", online: false, createdAt: "" };
}
function fixture(): Options {
  const noop = vi.fn();
  const bindings = {
    ui: { openCommunity: vi.fn(), feedFilter: "saved", feedCommunitiesOpen: true, commentSortOrder: "newest", likePreviews: { 7: true }, setCommentSortOrder: noop },
    data: { feedSearchActive: false, postSearch: { posts: [] }, followingFeed: { posts: [] }, savedPosts: [post] },
    mutations: { closeFeedPostDetails: noop, closeFeedCommentDetail: vi.fn(), focusedCommentRootId: vi.fn(() => 11), openFeedPostDetails: noop, like: noop, openEditPost: noop, removeFeedPost: noop, syncFeedPost: noop },
  } as unknown as Options["bindings"];
  return {
    bindings, surface: { activePost: null, feedRoutePostId: 0, visiblePosts: [] },
    presentation: { uploadMediaFiles: async () => [], friendTaggedNames: {}, openPostDetailProfile: noop, renderPostDiscussion: vi.fn(() => <div />), refreshAfterRepost: noop, renderPosts: () => [] },
    inbox: { conversations: [conversation(1, "Bạn bè", "direct"), conversation(2, "Du lịch"), conversation(3, "Âm nhạc"), conversation(4, "Du lịch Việt"), conversation(5, "Khác")] },
    contacts: { friends: [], friendRequests: [] }, search: { friendBusyIds: new Set() },
    profile: { isProfileDesktop: false, profileMedia: null }, story: { retryStory: noop, cancelStory: noop, pendingStoryView: { status: "posting", percent: 99, kind: "Ảnh" } },
    tab: "feed", detailCommentId: null, feedQuery: "  HELLO ",
    closeLabel: "Close",
    view: { actOnFriend: noop, onScrollPosition: noop, mediaUploading: null, name: "me", onSearchSubmit: noop, openVisitor: noop, setActiveConversationId: vi.fn(), setChatListFilter: vi.fn(), setStoryDraft: noop, switchTab: vi.fn() },
    detail: { apiFetch: noop, friendTaggedNames: {}, onReactionUsers: noop, onShareToChat: noop, session: { token: "", sessionId: "s", user: { id: 1, username: "me", displayName: "Me", email: "" } }, setNotice: noop, targetLanguage: "en", translationPreferencesLoaded: true },
  };
}
function feedProps(result: ReturnType<typeof createFeedPagePresentation>): FeedSectionProps {
  return (result.feed.props.children[1] as ReactElement<FeedSectionProps>).props;
}
it("preserves source selection, optimistic previews and the unfiltered community card", () => {
  const options = fixture();
  const props = feedProps(createFeedPagePresentation(options));
  const directory = createFeedPagePresentation(options).renderCommunities(undefined, "du lịch", null);
  expect(directory.props.search).toBe("du lịch");
  expect(directory.props.groups).toBe(options.inbox.conversations);
  expect(props.normalizedSearch).toBe("hello");
  expect(props.pendingStory).toEqual(options.story.pendingStoryView);
  expect(props.searchedPosts[0]).toMatchObject({ id: 7, liked: true, likes: 3 });
  expect(post.liked).toBe(false);
  const community = (props.communityCard as ReactElement<ComponentProps<typeof CommunitySuggestions>>).props;
  expect(community.joinedItems?.map(item => item.id)).toEqual([2, 3, 4]);
  community.onOpenJoined?.(4);
  expect(options.bindings.ui.openCommunity).toHaveBeenCalledWith(4);
  community.onViewAll?.();
  expect(options.bindings.ui.openCommunity).toHaveBeenCalledWith();
});
it("keeps the feed mounted through routed details and closes the selected comment thread", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const options = fixture();
  const host = document.createElement("div");
  const mounted = createRoot(host);
  const render = async (o: Options) => {
    const page = createFeedPagePresentation(o);
    await act(async () => mounted.render(<>{page.detail}{page.feed}</>));
    return page;
  };
  try {
    await render(options);
    await act(async () => host.querySelector<HTMLButtonElement>('[data-testid="feed"]')?.click());
    const detail = await render({ ...options, detailCommentId: 13, surface: { ...options.surface, activePost: post, feedRoutePostId: 7 } });
    const props = (detail.detail as ReactElement<FeedPostDetailProps>).props;
    expect(props).toMatchObject({ pageMode: true, detailCommentId: 13 });
    expect(options.presentation.renderPostDiscussion).toHaveBeenCalledWith(post, options.presentation.openPostDetailProfile, true, undefined, undefined, 11, 13);
    props.closeFeedPostDetails();
    expect(options.bindings.mutations.closeFeedCommentDetail).toHaveBeenCalledWith(post, 13);
    expect(host.querySelector<HTMLButtonElement>('[data-testid="feed"]')?.hidden).toBe(true);
    const missing = await render({ ...options, surface: { ...options.surface, feedRoutePostId: 7 } });
    expect(missing.detail).toBeNull();
    expect(host.textContent).toContain("Close");
    await render(options);
    expect(host.querySelector<HTMLButtonElement>('[data-testid="feed"]')?.textContent).toBe("1");
  } finally {
    await act(async () => mounted.unmount());
    vi.unstubAllGlobals();
  }
});