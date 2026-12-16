import TopicOnboarding from './TopicOnboarding'
import FeedTopicRail from './FeedTopicRail'
import { useUiTranslation } from '@/shared/i18n/locale'
import { Link } from 'react-router-dom'
import { Camera } from 'lucide-react'
import { useNewsfeedCameraLayout } from '../hooks/useNewsfeedCameraLayout'
import { useLatest } from '../../../shared/hooks/useLatest'
import { collapseQuickReposts } from "../utils/feedRequestState";
import FeedModeration from "./FeedModeration";
import { userLabel } from "../../../shared/utils/userLabel";
import StoryTray from "./StoryTray";
import { useSeenStories } from "../utils/storySeen";
import UserAvatar from "../../../shared/ui/UserAvatar";

import FeedCommunitiesList from "./FeedCommunitiesList";
import FeedPendingPost from "./FeedPendingPost";
import FeedRecoveryPanel from './FeedRecoveryPanel';
import { feedJournalEnabled } from '../../../shared/lib/feedCreateJournal';
import { patchPostComments } from '../utils/postCacheMutation';
import FeedPostsFallback from "./FeedPostsFallback";
import { SocoEmptyState, SocoTextAction } from "../../../shared/ui/SocoUI";
import SocialFeedSidebar from "./SocialFeedSidebar";
import type { FriendSearchResult, FriendConnection } from "../../contacts";
import { type Conversation } from "../../chat";
import { type PendingStoryView, type Post, type Story, type StoryDraft } from "../types";
import type { ProfileMediaState } from "../../profile";
import { useSession } from "../../../shared/context/SessionContext";
import { useApi } from "../../../shared/context/ApiContext";
import { useState, useEffect, useRef, type SetStateAction } from "react";
import type { Tab } from "../../../shared/types/navigation";
import type { Dispatch, RefObject, ReactNode } from "react";

export type FeedSectionProps = {
  hidden?: boolean;
  communityPosts: Post[];
  setCommunityPosts: Dispatch<SetStateAction<Post[]>>;
  activePostId: number | null;
  activeStoryId: number | null;
  actOnFriend: (friend: FriendSearchResult | FriendConnection, decline?: boolean) => Promise<void>;
  conversationLoadingMore: boolean;
  conversations: Conversation[];
  feedCommunitiesOpen: boolean;
  feedFilter: "all" | "following" | "nearby" | "saved";
  feedInfiniteScrollRef: RefObject<HTMLDivElement | null>;
  feedLoadingMore: boolean;
  feedInitialLoading: boolean;
  feedPagingError: boolean;
  feedSearchActive: boolean;
  feedViewRef: RefObject<HTMLDivElement | null>;
  onScrollPosition: (top: number) => void;
  followingFeed: { refresh: () => void; syncPost: (post: Post) => void; removePost: (id: number) => void; posts: Post[]; loading: boolean; loadingMore: boolean; hasMore: boolean; error: string; loadMore: () => Promise<void>; };
  nearbyFeed?: FeedSectionProps["followingFeed"];
  friendBusyIds: Set<number>;
  friendRequests: FriendConnection[];
  friends: FriendConnection[];
  hasMoreConversations: boolean;
  isProfileDesktop: boolean;
  loadMoreConversations: () => Promise<void>;
  loadMorePosts: () => Promise<void>;
  loadSavedPosts: (more?: boolean, mode?: "open" | "refresh") => Promise<void>;
  mediaUploading: "chat" | "feed" | "profile" | "story" | null;
  name: string;
  normalizedSearch: string;
  onSearchSubmit: (query: string) => void;
  communityCard: ReactNode;
  openVisitor: (username: string) => void;
  pendingPost: Post | null;
  postComposerRef: RefObject<HTMLTextAreaElement | null>;
  posts: Post[];
  postSearch: { posts: Post[]; loading: boolean; loadingMore: boolean; hasMore: boolean; error: string; loadMore: (retryOnError?: boolean) => Promise<void>; retry: () => void; syncPost: (updated: Post) => void; removePost: (id: number) => void; };
  postText: string;
  profileMedia: ProfileMediaState | null;
  refreshPosts: () => Promise<void>;
  renderPosts: (items: Post[], showSave?: boolean, onOpen?: (id: number) => void, layout?: "classic" | "thread") => ReactNode[];
  searchedPosts: Post[];
  setActiveConversationId: Dispatch<SetStateAction<number | null>>;
  setActivePostId: Dispatch<SetStateAction<number | null>>;
  setActiveStoryId: Dispatch<SetStateAction<number | null>>;
  setChatListFilter: Dispatch<SetStateAction<"all" | "unread" | "groups">>;
  setFeedCheckInOpen: Dispatch<SetStateAction<boolean>>;
  setFeedComposerOpen: Dispatch<SetStateAction<boolean>>;
  setFeedFilter: Dispatch<SetStateAction<"all" | "following" | "nearby" | "saved">>;
  setPosts: Dispatch<SetStateAction<Post[]>>;
  setSavedPosts: Dispatch<SetStateAction<Post[]>>;
  setStories: Dispatch<SetStateAction<Story[]>>;
  setStoryDraft: Dispatch<SetStateAction<StoryDraft | null>>;
  stories: Story[];
  storyBusy: boolean;
  pendingStory: PendingStoryView | null;
  retryStory: () => void;
  cancelStory: () => void;
  switchTab: (nextTab: Tab) => void;
};

export default function FeedSection({
  hidden = false,
  communityPosts,
  setCommunityPosts,
  activePostId,
  activeStoryId,
  actOnFriend,
  conversationLoadingMore,
  conversations,
  feedCommunitiesOpen,
  feedFilter,
  feedInfiniteScrollRef,
  feedLoadingMore,
  feedInitialLoading,
  feedPagingError,
  feedSearchActive,
  feedViewRef,
  onScrollPosition,
  followingFeed,
  nearbyFeed,
  friendBusyIds,
  friendRequests,
  friends,
  hasMoreConversations,
  isProfileDesktop,
  loadMoreConversations,
  loadMorePosts,
  loadSavedPosts,
  mediaUploading,
  name,
  normalizedSearch,
  onSearchSubmit,
  communityCard,
  openVisitor,
  pendingPost,
  postComposerRef,
  posts,
  postSearch,
  postText,
  profileMedia,
  refreshPosts,
  renderPosts,
  searchedPosts,
  setActiveConversationId,
  setActivePostId,
  setActiveStoryId,
  setChatListFilter,
  setFeedCheckInOpen,
  setFeedComposerOpen,
  setFeedFilter,
  setPosts,
  setSavedPosts,
  setStories,
  setStoryDraft,
  stories,
  storyBusy,
  pendingStory,
  retryStory,
  cancelStory,
  switchTab,
}: FeedSectionProps) {
  const trUi = useUiTranslation()
  const mobileCamera = useNewsfeedCameraLayout()
  const { session } = useSession();
  const { apiFetch } = useApi();

  const [community, setCommunity] = useState<Conversation | null>(null);
  const [communityError, setCommunityError] = useState('');
  const [communityBusy, setCommunityBusy] = useState(false);
  const [communityMore, setCommunityMore] = useState(false);
  const [communityRetry, setCommunityRetry] = useState(0);
  const communityRevision = useRef(0);
  const communityId = community?.id;
  const apiFetchRef = useLatest(apiFetch);
  const trUiRef = useLatest(trUi);
  const setCommunityPostsRef = useLatest(setCommunityPosts);
  useEffect(() => {
    if (feedCommunitiesOpen) return;
    let active = true;
    queueMicrotask(() => { if (active) setCommunity(null); });
    return () => { active = false; };
  }, [feedCommunitiesOpen]);
  useEffect(() => {
    if (!communityId || !feedCommunitiesOpen) return;
    let active = true;
    const revision = ++communityRevision.current;
    queueMicrotask(() => {
      if (!active) return;
      setCommunityBusy(true);
      setCommunityError('');
      setCommunityPostsRef.current([]);
      setCommunityMore(false);
      void apiFetchRef.current(`/api/posts?communityId=${communityId}&limit=15&comments=preview`).then(async response => {
        if (!response.ok) throw new Error(trUiRef.current('feed.communityLoadError'));
        const items = await response.json() as Post[];
        if (active) { setCommunityPostsRef.current(items); setCommunityMore(items.length === 15); }
      }).catch(error => { if (active) setCommunityError(String(error)); }).finally(() => { if (active) setCommunityBusy(false); });
    });
    return () => { active = false; communityRevision.current = revision + 1; };
  }, [communityId, feedCommunitiesOpen, communityRetry, pendingPost?.id, apiFetchRef, trUiRef, setCommunityPostsRef]);
  async function moreCommunityPosts() {
    if (!community || communityBusy || !communityPosts.length) return;
    const id = community.id;
    const revision = communityRevision.current;
    setCommunityBusy(true); setCommunityError('');
    try {
      const response = await apiFetch(`/api/posts?communityId=${id}&limit=15&comments=preview&before=${communityPosts.at(-1)?.id}`);
      if (!response.ok) throw new Error(trUi('feed.communityLoadError'));
      const items = await response.json() as Post[];
      if (revision !== communityRevision.current) return;
      setCommunityPosts(current => current[0]?.communityId === id ? [...current, ...items.filter(item => !current.some(p => p.id === item.id))] : current);
      setCommunityMore(items.length === 15);
    } catch (error) { if (revision === communityRevision.current) setCommunityError(String(error)); } finally { if (revision === communityRevision.current) setCommunityBusy(false); }
  }
  const seenStories = useSeenStories(session.sessionId);
  const storyDisplayName = userLabel(profileMedia?.displayName || session.user.displayName, name);
  return (
      <div
            className={`feed-view zalo-feed-view social-feed app-mobile:px-0! app-mobile:pb-[max(24px,env(safe-area-inset-bottom))]! ${hidden ? "hidden!" : ""}`}
            inert={hidden}
            aria-hidden={hidden || undefined}
            ref={feedViewRef}
            onScroll={event => onScrollPosition(event.currentTarget.scrollTop)}
          >
            <FeedModeration
              request={apiFetch}
              onRemoved={(type, id) => {
                if (type === "post") {
                  setCommunityPosts((current) => current.filter(post => post.id !== id));
                  setPosts((current) =>
                    current.filter((post) => post.id !== id),
                  );
                  setSavedPosts((current) =>
                    current.filter((post) => post.id !== id),
                  );
                  postSearch.removePost(id);
                  nearbyFeed?.removePost(id);
                  if (activePostId === id) setActivePostId(null);
                } else if (type === "comment") {
                  void refreshPosts();
                } else {
                  setStories((current) =>
                    current.filter((story) => story.id !== id),
                  );
                  if (activeStoryId === id) setActiveStoryId(null);
                }
              }}
            />
            <div className="social-feed-grid flex w-full min-w-0 flex-col gap-0 p-0 app-desktop:mx-auto app-desktop:grid app-desktop:max-w-[700px] app-desktop:grid-cols-[minmax(0,1fr)] app-desktop:items-start app-desktop:justify-center app-desktop:gap-[22px] app-desktop:px-[18px] app-desktop:pt-[17px] app-desktop:pb-9 app-wide:max-w-[1040px] app-wide:grid-cols-[minmax(0,1fr)_minmax(260px,300px)] app-wide:gap-[18px] app-full:grid-cols-[minmax(0,620px)_minmax(260px,320px)] app-full:gap-[22px] app-full:px-6 app-full:pt-5">
              <div className="social-feed-center flex min-w-0 flex-col gap-0 app-desktop:gap-[15px] app-desktop:[&>*]:box-border app-desktop:[&>*]:w-full app-desktop:[&>*]:min-w-0">
                {!feedCommunitiesOpen && (<>
                {feedJournalEnabled() && !hidden && <FeedRecoveryPanel key={session.sessionId} onConfirmed={(entry, value) => {
                  if (entry.path === '/api/stories') {
                    const story = value as Story;
                    setStories(current => [story, ...current.filter(item => item.id !== story.id)]);
                  } else {
                    const post = value as Post;
                    if (entry.path === '/api/posts') {
                      setPosts(current => [post, ...current.filter(item => item.id !== post.id)]);
                    } else {
                      const patch = (items: Post[]) => items.map(item => item.id === post.id ? patchPostComments(item, post) : item);
                      setPosts(patch);
                      setSavedPosts(patch);
                      setCommunityPosts(patch);
                    }
                    followingFeed.syncPost(post);
                    nearbyFeed?.syncPost(post);
                    postSearch.syncPost(post);
                    void refreshPosts();
                  }
                }} />}
                <StoryTray
                  username={name}
                  displayName={storyDisplayName}
                  stories={stories}
                  seen={seenStories}
                  busy={storyBusy || mediaUploading === "story"}
                  pending={pendingStory}
                  onRetry={retryStory}
                  onCancel={cancelStory}
                  onCreate={() => setStoryDraft({ kind: "choose" })}
                  onOpen={setActiveStoryId}
                />


                </>)}
                <div className={feedCommunitiesOpen ? "feed zalo-feed" : "flex min-w-0 flex-col gap-0 rounded-none border-y border-border-subtle bg-card app-desktop:rounded-2xl app-desktop:border"} aria-busy={feedInitialLoading} data-slot="threads-feed">
                  {!feedCommunitiesOpen && <div className="flex min-w-0 items-center gap-3 border-b border-border-subtle px-4 py-4">
                    <UserAvatar username={name} name={storyDisplayName} size="md" />
                    <button type="button" disabled={Boolean(pendingPost) || mediaUploading === "feed"} onClick={() => setFeedComposerOpen(true)} className="min-h-10 min-w-0 flex-1 border-0 bg-transparent text-left text-ui-body text-muted-foreground">{trUi(postText.trim() ? "profile.continuePost" : "feed.threadPrompt")}</button>
                    <button type="button" disabled={Boolean(pendingPost) || mediaUploading === "feed"} onClick={() => setFeedComposerOpen(true)} aria-label={trUi(mobileCamera ? "feed.cameraMoment" : "feed.publishShort")} className={mobileCamera ? "grid size-11 shrink-0 place-items-center rounded-xl bg-primary text-primary-foreground hover:opacity-90" : "min-h-10 shrink-0 rounded-ui-md border border-border bg-card px-4 font-semibold text-foreground hover:bg-muted"}>{mobileCamera ? <Camera size={22} aria-hidden="true" /> : trUi("feed.publishShort")}</button>
                  </div>}
                  {!feedCommunitiesOpen && !hidden && feedFilter === 'all' && !feedSearchActive && <TopicOnboarding key={session.sessionId} request={apiFetch} />}
                  {!feedCommunitiesOpen && !hidden && feedFilter === 'all' && !feedSearchActive && <FeedTopicRail key={'rail-' + session.sessionId} request={apiFetch} />}
                  {feedCommunitiesOpen ? (
                    community ? <section className="flex min-w-0 flex-col gap-3 rounded-xl border border-border bg-card p-3">
                      <button type="button" onClick={() => setCommunity(null)} className="self-start text-sm">‹ {trUi('feed.community')}</button>
                      <h2 className="text-xl font-bold">{community.name}</h2>
                      <div className="flex gap-2"><button type="button" className="rounded-lg border border-border px-3 py-2" onClick={() => { switchTab('chat'); setChatListFilter('all'); setActiveConversationId(community.id); }}>{trUi('feed.communityChat')}</button></div>
                      {communityError && <button onClick={() => setCommunityRetry(value => value+1)}>{communityError} · {trUi('common.retry')}</button>}
                      {communityBusy && <span>{trUi('common.loadingDots')}</span>}
                      {!communityBusy && !communityError && !communityPosts.length && <p>{trUi('feed.communityEmpty')}</p>}
                      {renderPosts(communityPosts, isProfileDesktop, undefined, 'thread')}
                      {communityMore && <button type="button" disabled={communityBusy} onClick={() => void moreCommunityPosts()}>{trUi('feed.communityLoadMore')}</button>}
                    </section> : <FeedCommunitiesList
                      groups={conversations}
                      onOpenFeed={setCommunity}
                      onOpen={(id) => { switchTab("chat"); setChatListFilter("all"); setActiveConversationId(id); }}
                      hasMore={hasMoreConversations}
                      loadingMore={conversationLoadingMore}
                      onLoadMore={() => void loadMoreConversations()}
                    />
                  ) : (<>
                  {pendingPost && <FeedPendingPost post={pendingPost} />}


                  {feedInitialLoading
                    ? <FeedPostsFallback layout="thread" />
                    : renderPosts(collapseQuickReposts(searchedPosts), isProfileDesktop, undefined, "thread")}

                  {feedPagingError && (
                    <div role="alert" className="soco-feed-load-more">
                      <span>
                        {feedFilter === "nearby" ? nearbyFeed?.error : feedSearchActive
                          ? postSearch.error
                          : feedFilter === "following"
                            ? followingFeed.error
                            : "Không thể tải bài viết."}
                      </span>
                      <button
                        type="button"
                        onClick={() => {
                          if (feedFilter === "nearby") nearbyFeed?.refresh();
                          else if (feedSearchActive) postSearch.retry();
                          else if (feedFilter === "saved")
                            void loadSavedPosts(false, "refresh");
                          else if (feedFilter === "following")
                            followingFeed.refresh();
                          else if (posts.length === 0) void refreshPosts();
                          else void loadMorePosts();
                        }}
                      >{trUi("common.retry")}</button>
                    </div>
                  )}
                  <div
                    ref={feedInfiniteScrollRef}
                    aria-hidden="true"
                    style={{ height: 1 }}
                  />
                  {searchedPosts.length === 0 &&
                    !feedInitialLoading &&
                    (!feedLoadingMore || feedFilter === "saved") &&
                    !(feedSearchActive && postSearch.loading) &&
                    !(feedFilter === "following" && followingFeed.loading) &&
                    !feedPagingError && (
                      <div className="feed-empty">
                        <SocoEmptyState
                          title={
                            normalizedSearch
                              ? trUi("common.ui.noPostsFound")
                              : feedFilter === "following"
                                ? trUi("common.ui.noPosts")
                                : feedFilter === "saved"
                                  ? trUi("common.ui.noSavedPosts")
                                  : trUi("common.ui.noPosts")
                          }
                          description={
                            feedFilter === "nearby" && !normalizedSearch ? trUi("discover.postsEmpty", { count: 10 }) : normalizedSearch
                              ? trUi("common.ui.tryAnotherKeyword")
                              : feedFilter === "following"
                                ? trUi("feed.followingHint")
                                : feedFilter === "saved"
                                  ? trUi("common.ui.savePostHint")
                                  : trUi("common.ui.firstMoment")
                          }
                          action={
                            !normalizedSearch && feedFilter !== "nearby" && (
                              feedFilter === "following" ?
                                <Link className="text-primary hover:underline" to="/discover?tab=topics">{trUi("feed.topicCommunities")}</Link> :
                              <SocoTextAction
                                onClick={() =>
                                  feedFilter === "saved"
                                      ? setFeedFilter("all")
                                      : isProfileDesktop
                                        ? (setFeedCheckInOpen(false),
                                          setFeedComposerOpen(true))
                                        : postComposerRef.current?.focus()
                                }
                              >
                                {feedFilter === "saved"
                                    ? "Quay lại Bảng tin"
                                    : trUi("feed.newPost")}
                              </SocoTextAction>
                            )
                          }
                        />
                      </div>
                    )}
                  </>)}
                </div>
              </div>
              {!feedCommunitiesOpen && isProfileDesktop && (
                <SocialFeedSidebar
                  username={name}
                  sessionId={session.sessionId}
                  friends={friends}
                  friendRequests={friendRequests}
                  friendBusyIds={friendBusyIds}
                  request={apiFetch}
                  onFriend={(friend) => {
                    void actOnFriend(friend);
                  }}
                  onViewUser={openVisitor}
                  onViewContacts={() => switchTab("contacts")}
                  onSearchSubmit={onSearchSubmit}
                  communityCard={communityCard}
                />
              )}
            </div>
          </div>
  );
}