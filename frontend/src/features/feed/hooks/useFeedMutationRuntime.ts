import { resetPostDraftOnLogout } from "../utils/feedLogoutReset";
import type { Post } from "../types";
import type { Tab } from "../../../shared/types/navigation";
import type { useFeedDataRuntime } from "./useFeedDataRuntime";
import type { useFeedUiState } from "./useFeedUiState";
import { usePostSync } from "./usePostSync";
import { useProfilePosts, type UseProfilePostsDeps } from "./useProfilePosts";
import { usePostComposer, type UsePostComposerDeps } from "./usePostComposer";
import { usePostReactions } from "./usePostReactions";
import { usePostComments } from "./usePostComments";
import { usePostDetailNavigation } from "./usePostDetailNavigation";

type ProfilePosts = Pick<UseProfilePostsDeps, "profilePosts" | "setProfilePosts" | "setProfileHasMore" | "setProfilePostsBusy" | "setProfilePostsError"> & {
  profileHeadingRef: UseProfilePostsDeps["headingRef"];
  profileLoadSequence: UseProfilePostsDeps["profileLoadSequenceRef"];
  profilePagingBusy: UseProfilePostsDeps["profilePagingBusyRef"];
  setProfileComposerOpen: UsePostComposerDeps["setProfileComposerOpen"];
};

type Options = Pick<UsePostComposerDeps, "actionLocks" | "friends" | "mediaUploading" | "name"> & {
  data: Pick<ReturnType<typeof useFeedDataRuntime>, "feedRevision" | "followingFeed" | "postSearch" | "removeFeedPost" | "syncFeedPost" | "setPosts" | "setSavedPosts" | "patchRoutedPost" | "refreshPosts" | "savedPosts" | "routedPost"> & Partial<Pick<ReturnType<typeof useFeedDataRuntime>, "nearbyFeed">>;
  ui: Pick<ReturnType<typeof useFeedUiState>, "setCommunityPosts" | "feedCheckInLocation" | "feedCheckInOpen" | "pendingPost" | "setFeedCheckInLocation" | "setFeedCheckInOpen" | "setFeedComposerOpen" | "setPendingPost" | "setLikePreviews" | "setPendingComments" | "setActivePostId">;
  profile: ProfilePosts;
  tab: Tab;
  profileTimelineVisible: boolean;
  sessionId: string;
  visiblePosts: Post[];
  visibleProfilePosts: Post[];
};

/** Feed writes share cache owners, mutation locks, profile paging and detail navigation. */
export function useFeedMutationRuntime({ data, ui, profile, tab, profileTimelineVisible, sessionId, visiblePosts, visibleProfilePosts, ...context }: Options) {
  const { feedRevision, followingFeed: following, nearbyFeed, postSearch, removeFeedPost: removeFeedDataPost, syncFeedPost: syncFeedDataPost, setPosts, setSavedPosts, patchRoutedPost, refreshPosts, savedPosts, routedPost } = data;
  const followingFeed = nearbyFeed ? { ...following, syncPost: (post: Post) => { following.syncPost(post); nearbyFeed.syncPost(post); }, removePost: (id: number) => { following.removePost(id); nearbyFeed.removePost(id); }, patchPost: (id: number, update: (post: Post) => Post) => { following.patchPost(id, update); nearbyFeed.patchPost(id, update); } } : following;
  const { profilePosts, setProfilePosts, setProfileHasMore, setProfilePostsBusy, setProfilePostsError } = profile;
  const { removeFeedPost, syncFeedPost } = usePostSync({
    setCommunityPosts: ui.setCommunityPosts, feedRevisionRef: feedRevision, followingFeed, postSearch, removeFeedDataPost, setProfilePosts, syncFeedDataPost,
  });
  const { loadProfilePosts } = useProfilePosts({
    timelineVisible: profileTimelineVisible || tab === "travel",
    headingRef: profile.profileHeadingRef, feedRevisionRef: feedRevision,
    profileLoadSequenceRef: profile.profileLoadSequence, profilePagingBusyRef: profile.profilePagingBusy,
    profilePosts, setProfileHasMore, setProfilePosts, setProfilePostsBusy, setProfilePostsError,
  });
  const composer = usePostComposer({ ...ui, ...context, feedRevisionRef: feedRevision, setPosts, setProfilePosts, setProfileComposerOpen: profile.setProfileComposerOpen, syncFeedPost, tab, profileTimelineVisible });
  const caches = { patchRoutedPost: (id: number, update: (post: Post) => Post) => {
    patchRoutedPost(id, update);
    ui.setCommunityPosts(current => current.length ? current.map(post => post.id === id ? update(post) : post) : current);
  }, actionLocks: context.actionLocks, feedRevisionRef: feedRevision, followingFeed, postSearch, setPosts, setProfilePosts, setSavedPosts };
  const reactions = usePostReactions({ ...caches, refreshPosts, setLikePreviews: ui.setLikePreviews });
  const comments = usePostComments({ ...caches, name: context.name, setPendingComments: ui.setPendingComments, syncFeedPost });
  const navigation = usePostDetailNavigation({
    sessionId, setActivePostId: ui.setActivePostId,
    resolveAuthor: id => [...visiblePosts, ...visibleProfilePosts, ...savedPosts, ...postSearch.posts, ...followingFeed.posts, ...(nearbyFeed?.posts ?? []), ...(routedPost ? [routedPost] : [])].find(post => post.id === id)?.author,
  });
  return { removeFeedPost, syncFeedPost, loadProfilePosts, resetDraftOnLogout: () => resetPostDraftOnLogout(composer), ...composer, ...reactions, ...comments, ...navigation };
}