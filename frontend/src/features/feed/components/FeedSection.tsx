import { useUiTranslation } from '@/shared/i18n/locale'
import { collapseQuickReposts } from "../utils/feedRequestState";
import FeedModeration from "./FeedModeration";
import { userLabel } from "../../../shared/utils/userLabel";
import StoryTray from "./StoryTray";
import { useSeenStories } from "../utils/storySeen";
import UserAvatar from "../../../shared/ui/UserAvatar";
import { ChevronDown, Ellipsis } from "lucide-react";
import { DropdownMenu, DropdownMenuTrigger, DropdownMenuContent, DropdownMenuRadioGroup, DropdownMenuRadioItem, DropdownMenuItem } from "../../../shared/ui/dropdown-menu";

import FeedCommunitiesList from "./FeedCommunitiesList";
import FeedPendingPost from "./FeedPendingPost";
import FeedPostsFallback from "./FeedPostsFallback";
import { SocoEmptyState, SocoTextAction } from "../../../shared/ui/SocoUI";
import SocialFeedSidebar from "./SocialFeedSidebar";
import type { FriendSearchResult, FriendConnection } from "../../contacts";
import { type Conversation } from "../../chat";
import { type PendingStoryView, type Post, type Story, type StoryDraft } from "../types";
import type { ProfileMediaState } from "../../profile";
import { type Session } from "../../../shared/types/session";
import { useRef, type SetStateAction } from "react";
import type { Tab } from "../../../shared/types/navigation";
import type { Dispatch, RefObject, ReactNode } from "react";

export type FeedSectionProps = {
  activePostId: number | null;
  activeStoryId: number | null;
  actOnFriend: (friend: FriendSearchResult | FriendConnection, decline?: boolean) => Promise<void>;
  addFeedFiles: (files: File[]) => Promise<void>;
  apiFetch: (path: string, init?: RequestInit) => Promise<Response>;
  conversationLoadingMore: boolean;
  conversations: Conversation[];
  feedCommunitiesOpen: boolean;
  feedFilter: "all" | "following" | "latest" | "saved";
  feedFiltersPill: { hostRef: (node: HTMLDivElement | null) => void; activeRef: (node: HTMLButtonElement | null) => void; pillRef: (node: HTMLSpanElement | null) => void; };
  feedInfiniteScrollRef: RefObject<HTMLDivElement | null>;
  feedLoadingMore: boolean;
  feedInitialLoading: boolean;
  feedPagingError: boolean;
  feedSearchActive: boolean;
  feedViewRef: RefObject<HTMLDivElement | null>;
  followingFeed: { refresh: () => void; syncPost: (post: Post) => void; removePost: (id: number) => void; posts: Post[]; loading: boolean; loadingMore: boolean; hasMore: boolean; error: string; loadMore: () => Promise<void>; };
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
  session: Session;
  setActiveConversationId: Dispatch<SetStateAction<number | null>>;
  setActivePostId: Dispatch<SetStateAction<number | null>>;
  setActiveStoryId: Dispatch<SetStateAction<number | null>>;
  setChatListFilter: Dispatch<SetStateAction<"all" | "unread" | "groups">>;
  setFeedCheckInOpen: Dispatch<SetStateAction<boolean>>;
  setFeedCommunitiesOpen: Dispatch<SetStateAction<boolean>>;
  setFeedComposerOpen: Dispatch<SetStateAction<boolean>>;
  setFeedFilter: Dispatch<SetStateAction<"all" | "following" | "latest" | "saved">>;
  setPosts: Dispatch<SetStateAction<Post[]>>;
  setSavedPosts: Dispatch<SetStateAction<Post[]>>;
  setSearchHasScrolled: Dispatch<SetStateAction<boolean>>;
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
  activePostId,
  activeStoryId,
  addFeedFiles,
  actOnFriend,
  apiFetch,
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
  followingFeed,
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
  session,
  setActiveConversationId,
  setActivePostId,
  setActiveStoryId,
  setChatListFilter,
  setFeedCheckInOpen,
  setFeedComposerOpen,
  setFeedFilter,
  setPosts,
  setSavedPosts,
  setSearchHasScrolled,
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
  const mediaInput = useRef<HTMLInputElement>(null);

  const filterLabels = { all: trUi("feed.forYou"), following: trUi("feed.following"), latest: trUi("common.newest"), saved: trUi("common.saved") };
  const refreshFeed = () => { if (feedFilter === "following") followingFeed.refresh(); else if (feedFilter === "saved") void loadSavedPosts(false, "refresh"); else void refreshPosts(); };
  const seenStories = useSeenStories(session.sessionId);
  const storyDisplayName = userLabel(profileMedia?.displayName || session.user.displayName, name);
  return (
      <div
            className="feed-view zalo-feed-view social-feed app-mobile:px-0! app-mobile:pb-[max(24px,env(safe-area-inset-bottom))]!"
            ref={feedViewRef}
            onScroll={(event) => {
              if (feedSearchActive && event.currentTarget.scrollTop > 0)
                setSearchHasScrolled(true);
            }}
          >
            <FeedModeration
              request={apiFetch}
              onRemoved={(type, id) => {
                if (type === "post") {
                  setPosts((current) =>
                    current.filter((post) => post.id !== id),
                  );
                  setSavedPosts((current) =>
                    current.filter((post) => post.id !== id),
                  );
                  postSearch.removePost(id);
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

                <header className="flex min-w-0 items-center justify-between px-4 py-2">
                  <DropdownMenu>
                    <DropdownMenuTrigger className="inline-flex items-center gap-2 border-0 bg-transparent p-0 text-lg font-semibold text-foreground" aria-label={trUi("feed.feedFilter")}>
                      {filterLabels[feedFilter]} <ChevronDown size={16} aria-hidden="true" />
                    </DropdownMenuTrigger>
                    <DropdownMenuContent align="start">
                      <DropdownMenuRadioGroup value={feedFilter} onValueChange={value => {
                        if (value === "all" || value === "following" || value === "latest" || value === "saved") setFeedFilter(value);
                      }}>
                        {(["all", "following", "latest", "saved"] as const).map(value => <DropdownMenuRadioItem key={value} value={value}>{filterLabels[value]}</DropdownMenuRadioItem>)}
                      </DropdownMenuRadioGroup>
                    </DropdownMenuContent>
                  </DropdownMenu>
                  <DropdownMenu>
                    <DropdownMenuTrigger className="grid size-9 place-items-center rounded-full border-0 bg-transparent text-foreground hover:bg-muted" aria-label={trUi("feed.postOptions")}><Ellipsis size={22} /></DropdownMenuTrigger>
                    <DropdownMenuContent align="end">
                      <DropdownMenuItem onSelect={() => mediaInput.current?.click()}>{trUi("feed.addMedia")}</DropdownMenuItem>
                      <DropdownMenuItem onSelect={refreshFeed}>{trUi("common.retry")}</DropdownMenuItem>
                      <DropdownMenuItem onSelect={() => setStoryDraft({ kind: "choose" })}>{trUi("feed.createStory")}</DropdownMenuItem>
                      <DropdownMenuItem onSelect={() => { setFeedCheckInOpen(true); setFeedComposerOpen(true); }}>{trUi("common.ui.addCheckin")}</DropdownMenuItem>
                    </DropdownMenuContent>
                  </DropdownMenu>
                </header>
                </>)}
                <div className={feedCommunitiesOpen ? "feed zalo-feed" : "flex min-w-0 flex-col gap-0 rounded-none border-y border-border-subtle bg-card app-desktop:rounded-2xl app-desktop:border"} aria-busy={feedInitialLoading} data-slot="threads-feed">
                  <input ref={mediaInput} type="file" accept="image/*,video/*" multiple className="sr-only" aria-label={trUi("common.ui.chooseMediaPost")} onChange={event => { const files = Array.from(event.currentTarget.files ?? []); event.currentTarget.value = ""; if (files.length) { setFeedComposerOpen(true); void addFeedFiles(files); } }} />
                  {!feedCommunitiesOpen && <div className="flex min-w-0 items-center gap-3 border-b border-border-subtle px-4 py-4">
                    <UserAvatar username={name} name={storyDisplayName} className="size-10! shrink-0!" />
                    <button type="button" disabled={Boolean(pendingPost) || mediaUploading === "feed"} onClick={() => setFeedComposerOpen(true)} className="min-h-10 min-w-0 flex-1 border-0 bg-transparent text-left text-ui-body text-muted-foreground">{trUi(postText.trim() ? "profile.continuePost" : "feed.threadPrompt")}</button>
                    <button type="button" disabled={Boolean(pendingPost) || mediaUploading === "feed"} onClick={() => setFeedComposerOpen(true)} className="min-h-10 shrink-0 rounded-ui-md border border-border bg-card px-4 font-semibold text-foreground hover:bg-muted">{trUi("feed.publishShort")}</button>
                  </div>}
                  {feedCommunitiesOpen ? (
                    <FeedCommunitiesList
                      groups={conversations}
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
                        {feedSearchActive
                          ? postSearch.error
                          : feedFilter === "following"
                            ? followingFeed.error
                            : "Không thể tải bài viết."}
                      </span>
                      <button
                        type="button"
                        onClick={() => {
                          if (feedSearchActive) postSearch.retry();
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
                                ? trUi("common.ui.noFriendPosts")
                                : feedFilter === "saved"
                                  ? trUi("common.ui.noSavedPosts")
                                  : trUi("common.ui.noPosts")
                          }
                          description={
                            normalizedSearch
                              ? trUi("common.ui.tryAnotherKeyword")
                              : feedFilter === "following"
                                ? trUi("common.ui.friendsSeePosts")
                                : feedFilter === "saved"
                                  ? trUi("common.ui.savePostHint")
                                  : trUi("common.ui.firstMoment")
                          }
                          action={
                            !normalizedSearch && (
                              <SocoTextAction
                                onClick={() =>
                                  feedFilter === "following"
                                    ? switchTab("contacts")
                                    : feedFilter === "saved"
                                      ? setFeedFilter("all")
                                      : isProfileDesktop
                                        ? (setFeedCheckInOpen(false),
                                          setFeedComposerOpen(true))
                                        : postComposerRef.current?.focus()
                                }
                              >
                                {feedFilter === "following"
                                  ? trUi("contacts.findFriendsAlt")
                                  : feedFilter === "saved"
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