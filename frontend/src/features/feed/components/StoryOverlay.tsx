import type { ApiRequest } from "@/shared/types/api";
import StoryViewer from "./StoryViewer";
import { type Story } from "../types";
import { useContext, useEffect, useState, type SetStateAction } from "react";
import { SessionContext } from "../../../shared/context/SessionContext";
import { markStorySeen } from "../utils/storySeen";
import type { Dispatch } from "react";

export type StoryOverlayProps = {
  activeStory: Story | null;
  request: ApiRequest;
  deleteStory: (story: Story) => Promise<void>;
  name: string;
  openVisitor: (username: string) => void;
  openMessages: () => void;
  replyToStory: (story: Story, message: string) => Promise<boolean>;
  reportStory: (story: Story) => Promise<void>;
  setActiveStoryId: Dispatch<SetStateAction<number | null>>;
  shareStory: (story: Story) => Promise<void>;
  stories: Story[];
  storyBusy: boolean;
};

export default function StoryOverlay({
  activeStory,
  request,
  deleteStory,
  name,
  openVisitor,
  openMessages,
  replyToStory,
  reportStory,
  setActiveStoryId,
  shareStory,
  stories,
  storyBusy,
}: StoryOverlayProps) {
  const scope = useContext(SessionContext)?.session.sessionId;
  const storyId = activeStory?.id;
  // Retain unsent drafts across viewer close/open within this session only.
  const [replyDrafts, setReplyDrafts] = useState<Record<number, string>>({});
  useEffect(() => {
    if (scope && storyId !== undefined) markStorySeen(scope, storyId);
  }, [scope, storyId]);
  if (!activeStory) return null;
  return (
      <StoryViewer
            activeStory={activeStory}
            request={request}
            stories={stories}
            name={name}
            storyBusy={storyBusy}
            deleteStory={deleteStory}
            setActiveStoryId={setActiveStoryId}
            onReply={replyToStory}
            replyDrafts={replyDrafts}
            setReplyDrafts={setReplyDrafts}
            onOpenMessages={openMessages}
            onProfile={openVisitor}
            onShare={(story) => void shareStory(story)}
            onReport={(story) => void reportStory(story)}
          />
  );
}