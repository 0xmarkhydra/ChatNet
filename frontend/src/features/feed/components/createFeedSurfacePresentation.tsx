import type { ComponentProps } from "react";
import type { MediaAttachment } from "../../../shared/utils/media";
import type { Session } from "../../../shared/types/session";
import type { useFeedUiState } from "../hooks/useFeedUiState";
import type { useFeedDataRuntime } from "../hooks/useFeedDataRuntime";
import type { useFeedMutationRuntime } from "../hooks/useFeedMutationRuntime";
import type { FriendConnection } from "../../contacts";
import { FeedDiscussionPresenter } from "./createFeedDiscussionPresenter";
import { createFeedPostListPresenter } from "./createFeedPostListPresenter";

type DiscussionProps = ComponentProps<typeof FeedDiscussionPresenter>;
type Card = Parameters<typeof createFeedPostListPresenter>[0]["card"];
type Options = {
  ui: Pick<ReturnType<typeof useFeedUiState>, "commentSortOrder" | "pendingComments" | "commentEditors" | "setCommentEditors" | "likePreviews" | "feedFilter">;
  data: Pick<ReturnType<typeof useFeedDataRuntime>, "refreshPosts" | "feedSearchActive"> & {
    nearbyFeed?: Pick<ReturnType<typeof useFeedDataRuntime>["nearbyFeed"], "refresh">;
    followingFeed: Pick<ReturnType<typeof useFeedDataRuntime>["followingFeed"], "refresh">;
    postSearch: Pick<ReturnType<typeof useFeedDataRuntime>["postSearch"], "retry">;
  };
  mutations: Pick<ReturnType<typeof useFeedMutationRuntime>, "addComment" | "openFeedCommentDetail" | "manageFeedComment" | "reportFeedComment" | "setCommentLike" | "syncFeedPost" | "removeFeedPost" | "like" | "openEditPost" | "replaceFeedPostDetails" | "openFeedCommentThread" | "loadProfilePosts">;
  session: Pick<Session, "sessionId" | "token" | "user">;
  name: string;
  ownDisplayName?: string;
  profileTimelineVisible: boolean;
  api: string;
  apiFetch: Card["apiFetch"];
  setNotice: Card["setNotice"];
  targetLanguage: string;
  translationPreferencesLoaded: boolean;
  uploadMediaFiles: (files: File[], scope: "feed") => Promise<MediaAttachment[]>;
  friends: FriendConnection[];
  openVisitor: (username: string, returnTo?: string) => void;
  onShareToChat: Card["onShareToChat"];
  onReactionUsers: Parameters<typeof createFeedPostListPresenter>[0]["onReactionUsers"];
};

/** Feed cards and discussions share the same account, cache owners and navigation actions. */
export function createFeedSurfacePresentation(o: Options) {
  const { ui, data, mutations, session, friends, openVisitor, onReactionUsers, profileTimelineVisible } = o;
  const { replaceFeedPostDetails, openFeedCommentThread, loadProfilePosts } = mutations;
  const friendTaggedNames = Object.fromEntries(friends.map(friend => [friend.username, friend.displayName || friend.username]));
  const discussionOptions: DiscussionProps["options"] = {
    sessionId: session.sessionId, sortOrder: ui.commentSortOrder, pendingComments: ui.pendingComments,
    commentEditors: ui.commentEditors, setCommentEditors: ui.setCommentEditors,
    api: o.api, token: session.token, targetLanguage: o.targetLanguage, translationPreferencesLoaded: o.translationPreferencesLoaded,
    currentUser: o.name, addComment: mutations.addComment, openCommentDetail: mutations.openFeedCommentDetail,
    uploadCommentMedia: file => o.uploadMediaFiles([file], "feed"), manageFeedComment: mutations.manageFeedComment,
    reportFeedComment: mutations.reportFeedComment, setCommentLike: mutations.setCommentLike,
  };
  const card: Omit<Card, "onRepostChanged"> = {
    name: o.name, onAuthorOpen: openVisitor, ownDisplayName: o.ownDisplayName || session.user.displayName || o.name,
    apiFetch: o.apiFetch, syncFeedPost: mutations.syncFeedPost, removeFeedPost: mutations.removeFeedPost,
    setNotice: o.setNotice, token: session.token, translationPreferencesLoaded: o.translationPreferencesLoaded,
    targetLanguage: o.targetLanguage, likePreviews: ui.likePreviews, like: mutations.like,
    onEditPost: mutations.openEditPost, onShareToChat: o.onShareToChat, taggedNames: friendTaggedNames,
  };
  function openPostDetailProfile(username: string) {
    const returnTo = replaceFeedPostDetails();
    openVisitor(username, returnTo);
  }

  function renderPostDiscussion(...discussion: DiscussionProps["discussion"]) {
    return <FeedDiscussionPresenter key={discussion[0].id} discussion={discussion} options={discussionOptions} />;
  }

  function refreshAfterRepost() {
    void data.refreshPosts();
    // Invalidate the following timeline even while another tab is visible.
    data.followingFeed.refresh();
    if (ui.feedFilter === 'nearby') data.nearbyFeed?.refresh();
    if (data.feedSearchActive) data.postSearch.retry();
    if (profileTimelineVisible) void loadProfilePosts(false, true);
  }

  const acceptedCommentFriends = new Set(friends.filter(friend => friend.status === 'accepted').map(friend => friend.username));
  const renderPosts = createFeedPostListPresenter({
    card: { ...card, onRepostChanged: refreshAfterRepost },
    onOpenPost: openFeedCommentThread,
    renderDiscussion: post => renderPostDiscussion(post, openVisitor, false, acceptedCommentFriends, rootId => openFeedCommentThread(post.id, rootId)),
    onReactionUsers,
  });
  return { uploadMediaFiles: o.uploadMediaFiles, openPostDetailProfile, renderPostDiscussion, refreshAfterRepost, renderPosts, friendTaggedNames };
}