import { createOpenOwnStory } from "../utils/createOpenOwnStory";
import type { ApiRequest } from "../../../shared/types/api";
import type { Story } from "../types";
import { useStoryReferenceViewer } from "./useStoryReferenceViewer";
import type { ComponentProps } from "react";
import type StoryRouteStatus from "../components/StoryRouteStatus";

/** A chat-linked Story must never fall back to the feed list when authorization fails. */
export function useStoryViewerSurface({ sessionId, isStoryReply, activeStoryId, request, stories, storyLoadState, refreshStories, name, setActiveStoryId }: {
  sessionId: string; isStoryReply: boolean; activeStoryId: number | null;
  request: ApiRequest; stories: Story[];
  storyLoadState: ComponentProps<typeof StoryRouteStatus>["state"];
  refreshStories: () => Promise<void>;
  name: string;
  setActiveStoryId: (id: number) => void;
}) {
  const isReferencedStory = isStoryReply;
  const referenceViewer = useStoryReferenceViewer(sessionId, isReferencedStory ? activeStoryId : null, request);
  const activeStory = isReferencedStory ? referenceViewer.story : stories.find(story => story.id === activeStoryId) ?? null;
  return {
    activeStory,
    openOwnStory: createOpenOwnStory(stories, name, setActiveStoryId),
    viewerStories: isReferencedStory ? (activeStory ? [activeStory] : []) : stories,
    viewerLoadState: isReferencedStory ? referenceViewer.status : storyLoadState,
    retryViewer: isReferencedStory ? referenceViewer.retry : () => void refreshStories(),
  };
}
