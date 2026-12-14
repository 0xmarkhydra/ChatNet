import type { ComponentProps } from "react";
import type { Tab } from "../../../shared/types/navigation";
import type { useFeedUiState } from "../hooks/useFeedUiState";
import type { useStoryActions } from "../hooks/useStoryActions";
import type { useStoryCreationRoute } from "../hooks/useStoryCreationRoute";
import type { useStoryViewerSurface } from "../hooks/useStoryViewerSurface";
import StoryOverlay from "./StoryOverlay";
import StoryDraftOverlay from "./StoryDraftOverlay";
import StoryRouteStatus from "./StoryRouteStatus";
import { pickViewProps } from "../../../shared/utils/pickViewProps";

type ViewerProps = ComponentProps<typeof StoryOverlay>;
type DraftProps = ComponentProps<typeof StoryDraftOverlay>;

type Options = Pick<ViewerProps, "request" | "name" | "openVisitor" | "openMessages"> & {
  sessionId: string;
  userId: number;
  tab: Tab;
  mediaUploading: DraftProps["mediaUploading"];
  ui: Pick<ReturnType<typeof useFeedUiState>, "activeStoryId" | "setActiveStoryId" | "storyBusy">;
  viewer: ReturnType<typeof useStoryViewerSurface>;
  actions: Pick<ReturnType<typeof useStoryActions>, "createStory" | "deleteStory" | "replyToStory" | "reportStory" | "shareStory">;
  creation: ReturnType<typeof useStoryCreationRoute>;
};

/** Keep the viewer mounted within its session even when closed, retaining reply drafts. */
export function createStoryOverlayPresentation({ sessionId, userId, tab, mediaUploading, ui, viewer, actions, creation, ...shared }: Options) {
  const { activeStory, viewerStories, viewerLoadState, retryViewer } = viewer;
  const { storyDraft, setStoryDraft } = creation;
  return {
    viewer: <>
      {ui.activeStoryId !== null && !activeStory && (
        <StoryRouteStatus state={viewerLoadState} onClose={() => ui.setActiveStoryId(null)} onRetry={retryViewer} />
      )}
      <StoryOverlay
        key={sessionId}
        {...shared}
        {...pickViewProps(actions, ["deleteStory", "replyToStory", "reportStory", "shareStory"])}
        activeStory={activeStory}
        stories={viewerStories}
        setActiveStoryId={ui.setActiveStoryId}
        storyBusy={ui.storyBusy}
      />
    </>,
    draft: storyDraft && (tab === "feed" || tab === "profile") ? (
      <StoryDraftOverlay
        createStory={actions.createStory}
        mediaUploading={mediaUploading}
        setStoryDraft={setStoryDraft}
        storyBusy={ui.storyBusy}
        storyDraft={storyDraft}
        draftKey={String(userId)}
      />
    ) : null,
  };
}
