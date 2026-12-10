import type { ComponentProps } from "react";
import type { Tab } from "../../../shared/types/navigation";
import type { FriendConnection } from "../../contacts";
import { FeedDiscussionPresenter } from "./createFeedDiscussionPresenter";
import { createFeedPostListPresenter } from "./createFeedPostListPresenter";

type DiscussionProps = ComponentProps<typeof FeedDiscussionPresenter>;
type Card = Parameters<typeof createFeedPostListPresenter>[0]["card"];
type Options = {
  discussionOptions: DiscussionProps["options"];
  card: Omit<Card, "onRepostChanged">;
  friends: FriendConnection[];
  openVisitor: (username: string, returnTo?: string) => void;
  replaceFeedPostDetails: () => string | undefined;
  openFeedCommentThread: (postId: number, rootId?: number) => void;
  onReactionUsers: Parameters<typeof createFeedPostListPresenter>[0]["onReactionUsers"];
  refreshPosts: () => Promise<void>;
  refreshFollowing: () => void;
  retrySearch: () => void;
  loadProfilePosts: (more?: boolean, force?: boolean) => Promise<void>;
  tab: Tab; feedFilter: string; feedSearchActive: boolean;
};

/** Shared post/detail presentation, keeping component identities and refresh order intact. */
export function createFeedSurfacePresentation({
  discussionOptions, card, friends, openVisitor, replaceFeedPostDetails,
  openFeedCommentThread, onReactionUsers, refreshPosts, refreshFollowing,
  retrySearch, loadProfilePosts, tab, feedFilter, feedSearchActive,
}: Options) {
  function openPostDetailProfile(username: string) {
    const returnTo = replaceFeedPostDetails();
    openVisitor(username, returnTo);
  }

  function renderPostDiscussion(...discussion: DiscussionProps["discussion"]) {
    return <FeedDiscussionPresenter key={discussion[0].id} discussion={discussion} options={discussionOptions} />;
  }

  function refreshAfterRepost() {
    void refreshPosts();
    if (feedFilter === 'following') refreshFollowing();
    if (feedSearchActive) retrySearch();
    if (tab === 'profile') void loadProfilePosts(false, true);
  }

  const acceptedCommentFriends = new Set(friends.filter(friend => friend.status === 'accepted').map(friend => friend.username));
  const renderPosts = createFeedPostListPresenter({
    card: { ...card, onRepostChanged: refreshAfterRepost },
    onOpenPost: openFeedCommentThread,
    renderDiscussion: post => renderPostDiscussion(post, openVisitor, false, acceptedCommentFriends, rootId => openFeedCommentThread(post.id, rootId)),
    onReactionUsers,
  });
  return { openPostDetailProfile, renderPostDiscussion, refreshAfterRepost, renderPosts };
}
