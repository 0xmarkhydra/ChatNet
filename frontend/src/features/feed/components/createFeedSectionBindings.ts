import type { ComponentProps } from "react";
import type FeedSection from "./FeedSection";
import { pickViewProps } from "../../../shared/utils/pickViewProps";

/** Feed's page consumes only its view-facing controller contracts. */
const FeedSectionFields = {
  ui: [
    "pendingPost", "activePostId", "activeStoryId", "feedCommunitiesOpen", "feedFilter", "feedViewRef",
    "setActivePostId", "setActiveStoryId", "setFeedCheckInOpen", "setFeedComposerOpen", "setFeedFilter",
    "storyBusy", "communityPosts", "setCommunityPosts", "postComposerRef",
  ],
  data: [
    "posts", "setPosts", "setSavedPosts", "stories", "setStories", "refreshPosts", "loadMorePosts",
    "loadSavedPosts", "followingFeed", "nearbyFeed", "feedSearchActive", "postSearch", "feedInitialLoading",
    "feedLoadingMore", "feedPagingError", "feedInfiniteScrollRef",
  ],
  mutations: [
    "postText",
  ],
} as const satisfies Record<string, readonly (keyof ComponentProps<typeof FeedSection>)[]>;

type FeedSectionProps = ComponentProps<typeof FeedSection>;
type FeedSectionOwners = { [Group in keyof typeof FeedSectionFields]: Pick<FeedSectionProps, (typeof FeedSectionFields)[Group][number]> };

export function createFeedSectionBindings(owners: FeedSectionOwners): Pick<FeedSectionProps, (typeof FeedSectionFields)[keyof typeof FeedSectionFields][number]> {
  return {
    ...pickViewProps(owners.ui, FeedSectionFields.ui),
    ...pickViewProps(owners.data, FeedSectionFields.data),
    ...pickViewProps(owners.mutations, FeedSectionFields.mutations),
  };
}
