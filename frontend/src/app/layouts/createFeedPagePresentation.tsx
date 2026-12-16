import type { ComponentProps } from "react";
import FeedSection from "../../features/feed/components/FeedSection";
import FeedPostDetail from "../../features/feed/components/FeedPostDetail";
import ExplorePosts from "../../features/discover/components/ExplorePosts";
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
  inbox: ["conversations", "conversationLoadingMore", "hasMoreConversations", "loadMoreConversations"],
  contacts: ["friends", "friendRequests"],
  search: ["friendBusyIds"],
  profile: ["isProfileDesktop", "profileMedia"],
} as const satisfies Record<string, readonly (keyof Feed)[]>;
type Owners = { [Group in keyof typeof fields]: Pick<Feed, (typeof fields)[Group][number]> };
type Bindings = Parameters<typeof createFeedSectionBindings>[0];
type Options = Owners & {
  story: Pick<ReturnType<typeof useStoryActions>, "retryStory" | "cancelStory" | "pendingStoryView">;
  bindings: {
    ui: Bindings["ui"] & Pick<Detail, "commentSortOrder" | "likePreviews" | "setCommentSortOrder">;
    data: Bindings["data"] & Pick<Parameters<typeof selectDisplayedFeedPosts>[0], "savedPosts">;
    mutations: Bindings["mutations"] & Pick<ReturnType<typeof useFeedMutationRuntime>, "closeFeedPostDetails" | "closeFeedCommentDetail" | "focusedCommentRootId" | "openFeedPostDetails" | "like" | "openEditPost" | "removeFeedPost" | "syncFeedPost">;
  };
  surface: Pick<ReturnType<typeof useFeedPostSurface>, "activePost" | "feedRoutePostId" | "visiblePosts">;
  presentation: ReturnType<typeof createFeedSurfacePresentation>;
  tab: Tab;
  detailCommentId: number | null;
  feedQuery: string;
  phoneSearchLayout: boolean;
  mobileQuery: string;
  communityTitle: string;
  closeLabel: string;
  view: Pick<Feed, "actOnFriend" | "onScrollPosition" | "mediaUploading" | "name" | "onSearchSubmit" | "openVisitor" | "setActiveConversationId" | "setChatListFilter" | "setStoryDraft" | "switchTab">;
  detail: Pick<Detail, "apiFetch" | "friendTaggedNames" | "onReactionUsers" | "onShareToChat" | "session" | "setNotice" | "targetLanguage" | "translationPreferencesLoaded">;
};

/** Compose the Feed route and detail without remounting the list when a routed post opens. */
export function createFeedPagePresentation(o: Options) {
  const { activePost, feedRoutePostId, visiblePosts } = o.surface;
  const { ui, data, mutations } = o.bindings;
  const { view, presentation, detailCommentId } = o;
  const query = o.mobileQuery.trim().toLocaleLowerCase("vi-VN");
  const conversations = o.phoneSearchLayout && ui.feedCommunitiesOpen && query
    ? o.inbox.conversations.filter(item => item.name.toLocaleLowerCase("vi-VN").includes(query))
    : o.inbox.conversations;
  const communityCard = <CommunitySuggestions
    title={o.communityTitle}
    joinedItems={o.inbox.conversations.filter(group => group.type === "group").slice(0, 3).map(group => ({
      id: group.id, name: group.name, memberCount: group.memberCount, avatarUrl: group.avatarUrl,
    }))}
    onViewAll={() => view.switchTab("discover")}
    onOpenJoined={id => { view.switchTab("chat"); view.setChatListFilter("all"); view.setActiveConversationId(id); }}
  />;
  return {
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
        {...pickViewProps(o.inbox, fields.inbox)}
        {...pickViewProps(o.contacts, fields.contacts)}
        {...pickViewProps(o.search, fields.search)}
        {...pickViewProps(o.profile, fields.profile)}
        {...pickViewProps(o.story, ["retryStory", "cancelStory"])}
        pendingStory={o.story.pendingStoryView}
        {...view}
        hidden={feedRoutePostId > 0}
        conversations={conversations}
        normalizedSearch={o.feedQuery.trim().toLocaleLowerCase("vi-VN")}
        communityCard={communityCard}
        nearbyPosts={ui.feedFilter === "nearby" ? <ExplorePosts key={o.detail.session.sessionId} request={o.detail.apiFetch} preview={false} onViewAll={() => {}} query={o.feedQuery} fixedRadiusKm={10} /> : null}
        renderPosts={presentation.renderPosts}
        searchedPosts={selectDisplayedFeedPosts({ searchActive: data.feedSearchActive, searchPosts: data.postSearch.posts, savedPosts: data.savedPosts, followingPosts: data.followingFeed.posts, visiblePosts, filter: ui.feedFilter, likePreviews: ui.likePreviews })}
      />
    </>,
  };
}