import type { ReactNode } from 'react'
import type { Conversation } from '../../features/chat'
import type { useFeedUiState } from '../../features/feed/hooks/useFeedUiState'
import { applyPostLikePreviews } from '../../features/feed/utils/applyPostLikePreviews'
import CommunityBoard from '../../features/feed/components/CommunityBoard'
import FeedCommunitiesList from '../../features/feed/components/FeedCommunitiesList'
import type { ComponentProps } from "react";
import FeedSection from "../../features/feed/components/FeedSection";
import FeedPostDetail from "../../features/feed/components/FeedPostDetail";
import CommunitySuggestions from "../../features/discover/components/CommunitySuggestions";
import { createFeedSectionBindings } from "../../features/feed/components/createFeedSectionBindings";
import type { createFeedSurfacePresentation } from "../../features/feed/components/createFeedSurfacePresentation";
import type { useFeedMutationRuntime } from "../../features/feed/hooks/useFeedMutationRuntime";
import type { useStoryActions } from "../../features/feed/hooks/useStoryActions";
import type { useFeedPostSurface } from "../../features/feed/hooks/useFeedPostSurface";
import type { Tab } from "../../shared/types/navigation";
import { pickViewProps } from "../../shared/utils/pickViewProps";
import { selectDisplayedFeedPosts } from "../selectors/feedListSelector";

type Feed = ComponentProps<typeof FeedSection>;
type Detail = ComponentProps<typeof FeedPostDetail>;
const fields = {
  contacts: ["friends", "friendRequests"],
  search: ["friendBusyIds"],
  profile: ["isProfileDesktop", "profileMedia"],
} as const satisfies Record<string, readonly (keyof Feed)[]>;
type Owners = { [Group in keyof typeof fields]: Pick<Feed, (typeof fields)[Group][number]> };
type Bindings = Parameters<typeof createFeedSectionBindings>[0];
type Options = Owners & {
  inbox: { conversations: Conversation[] };
  story: Pick<ReturnType<typeof useStoryActions>, "retryStory" | "cancelStory" | "pendingStoryView">;
  bindings: {
    ui: Bindings["ui"] & Pick<ReturnType<typeof useFeedUiState>, "openCommunity" | "communityPosts"> & Pick<Detail, "commentSortOrder" | "likePreviews" | "setCommentSortOrder">;
    data: Bindings["data"] & Pick<Parameters<typeof selectDisplayedFeedPosts>[0], "savedPosts">;
    mutations: Bindings["mutations"] & Pick<ReturnType<typeof useFeedMutationRuntime>, "closeFeedPostDetails" | "closeFeedCommentDetail" | "focusedCommentRootId" | "openFeedPostDetails" | "like" | "openEditPost" | "removeFeedPost" | "syncFeedPost">;
  };
  surface: Pick<ReturnType<typeof useFeedPostSurface>, "activePost" | "feedRoutePostId" | "visiblePosts">;
  presentation: ReturnType<typeof createFeedSurfacePresentation>;
  tab: Tab;
  detailCommentId: number | null;
  feedQuery: string;
  closeLabel: string;
  view: Pick<Feed, "actOnFriend" | "onScrollPosition" | "mediaUploading" | "name" | "onSearchSubmit" | "openVisitor" | "setStoryDraft" | "switchTab"> & { setActiveConversationId: (id: number) => void; setChatListFilter: (filter: "all") => void };
  detail: Pick<Detail, "apiFetch" | "friendTaggedNames" | "onReactionUsers" | "onShareToChat" | "session" | "setNotice" | "targetLanguage" | "translationPreferencesLoaded">;
};

/** Compose the Feed route and detail without remounting the list when a routed post opens. */
export function createFeedPagePresentation(o: Options) {
  const { activePost, feedRoutePostId, visiblePosts } = o.surface;
  const { ui, data, mutations } = o.bindings;
  const { view, presentation, detailCommentId } = o;
  const openChat = (id: number) => {
    view.switchTab("chat");
    view.setChatListFilter("all");
    view.setActiveConversationId(id);
  };
  const communityCard = <CommunitySuggestions
    joinedItems={o.inbox.conversations.filter(group => group.type === "group").slice(0, 3).map(group => ({
      id: group.id, name: group.name, memberCount: group.memberCount, avatarUrl: group.avatarUrl,
    }))}
    onViewAll={() => ui.openCommunity()}
    onOpenJoined={ui.openCommunity}
  />;
  return {
    renderCommunities: (id: number | undefined, search: string, suggestions: ReactNode) => id ? (
      <div className="mx-auto w-full min-w-0 max-w-feed-column overflow-clip rounded-2xl border border-border-subtle bg-card" data-slot="threads-feed">
        <CommunityBoard key={id} id={id} posts={ui.communityPosts} setPosts={ui.setCommunityPosts}
          onOpenChat={openChat} upload={presentation.uploadMediaFiles} uploading={Boolean(view.mediaUploading)}
          render={items => presentation.renderPosts(applyPostLikePreviews(items, ui.likePreviews), o.profile.isProfileDesktop, undefined, 'thread')} />
      </div>
    ) : (
      <FeedCommunitiesList groups={o.inbox.conversations} search={search} onOpen={openChat}>{suggestions}</FeedCommunitiesList>
    ),
    detail: activePost ? <FeedPostDetail
      {...o.detail}
      {...pickViewProps(ui, ["commentSortOrder", "likePreviews", "setCommentSortOrder"])}
      {...pickViewProps(mutations, ["like", "openEditPost", "removeFeedPost", "syncFeedPost"])}
      activePost={activePost}
      pageMode={o.tab === "feed" && feedRoutePostId > 0}
      detailCommentId={detailCommentId ?? undefined}
      closeFeedPostDetails={detailCommentId === null ? mutations.closeFeedPostDetails : () => mutations.closeFeedCommentDetail(activePost, detailCommentId)}
      name={view.name}
      profileMedia={o.profile.profileMedia}
      onRepostChanged={presentation.refreshAfterRepost}
      onOpenOriginal={mutations.openFeedPostDetails}
      openVisitor={presentation.openPostDetailProfile}
      postDiscussion={presentation.renderPostDiscussion(activePost, presentation.openPostDetailProfile, true, undefined, undefined, mutations.focusedCommentRootId(activePost.id), detailCommentId ?? undefined)}
    /> : null,
    feed: <>
      {feedRoutePostId > 0 && !activePost ? <div className="flex min-h-0 flex-1 flex-col items-center justify-center gap-3 p-6"><button type="button" onClick={mutations.closeFeedPostDetails} className="rounded-lg border border-border px-4 py-2">{o.closeLabel}</button></div> : null}
      <FeedSection
        {...createFeedSectionBindings(o.bindings)}
        {...pickViewProps(o.contacts, fields.contacts)}
        {...pickViewProps(o.search, fields.search)}
        {...pickViewProps(o.profile, fields.profile)}
        {...pickViewProps(o.story, ["retryStory", "cancelStory"])}
        pendingStory={o.story.pendingStoryView}
        {...view}
        hidden={feedRoutePostId > 0}
        normalizedSearch={o.feedQuery.trim().toLocaleLowerCase("vi-VN")}
        communityCard={communityCard}
        renderPosts={presentation.renderPosts}
        onOpenPost={mutations.openFeedPostDetails}
        searchedPosts={selectDisplayedFeedPosts({ searchActive: data.feedSearchActive, searchPosts: data.postSearch.posts, savedPosts: data.savedPosts, followingPosts: data.followingFeed.posts, nearbyPosts: data.nearbyFeed?.posts, visiblePosts, filter: ui.feedFilter, likePreviews: ui.likePreviews })}
      />
    </>,
  };
}