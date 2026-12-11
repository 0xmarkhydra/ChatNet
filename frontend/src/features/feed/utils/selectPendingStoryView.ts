import type { PendingStoryView } from "../types";
import type { PendingStory } from "../hooks/useStoryActions";

/** Derive the publishing preview without reporting 100% before server confirmation. */
export function selectPendingStoryView(pendingStory: PendingStory | null, mediaUploading: "chat" | "feed" | "story" | "profile" | null, mediaUploadProgress: { loaded: number; total: number } | null): PendingStoryView | null {
  const pendingStoryView: PendingStoryView | null = pendingStory
    ? {
        status: pendingStory.status,
        percent: mediaUploading === "story" && mediaUploadProgress?.total ? Math.min(99, Math.round((mediaUploadProgress.loaded / mediaUploadProgress.total) * 100)) : null,
        kind: "text" in pendingStory.input ? "Chữ" : pendingStory.input.file.type.startsWith("video/") ? "Video" : "Ảnh",
      }
    : null;
  return pendingStoryView;
}
