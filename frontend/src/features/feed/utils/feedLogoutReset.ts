import type { useFeedData } from "../hooks/useFeedData";
import type { usePostComposer } from "../hooks/usePostComposer";

type FeedData = ReturnType<typeof useFeedData>;
type Composer = ReturnType<typeof usePostComposer>;

export function resetFeedCollectionsOnLogout(data: Pick<FeedData, "setPosts" | "resetSavedPosts">) {
  data.setPosts([]);
  data.resetSavedPosts();
}

export function resetFeedPagingOnLogout(data: Pick<FeedData, "setHasMorePosts" | "setPostsLoadingMore" | "postsPagingBusy" | "setStories">) {
  data.setHasMorePosts(false);
  data.setPostsLoadingMore(false);
  data.postsPagingBusy.current = false;
  data.setStories([]);
}

export function resetPostDraftOnLogout(composer: Pick<Composer, "setPostText" | "setPostTaggedFriends" | "setPostFeelingId" | "setEditingPost" | "setPostEditBusy" | "draftBeforeEdit">) {
  composer.setPostText("");
  composer.setPostTaggedFriends([]);
  composer.setPostFeelingId("");
  composer.setEditingPost(null);
  composer.setPostEditBusy(false);
  composer.draftBeforeEdit.current = null;
}
