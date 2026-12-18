import type { ComponentProps } from "react";
import { createPostComposerPresenter } from "./createPostComposerPresenter";
import type { useFeedUiState } from "../hooks/useFeedUiState";
import type { useFeedMutationRuntime } from "../hooks/useFeedMutationRuntime";
import { pickViewProps } from "../../../shared/utils/pickViewProps";

type PresenterProps = ComponentProps<typeof createPostComposerPresenter>;
type ComposerProps = PresenterProps["props"];
type Ui = Pick<ReturnType<typeof useFeedUiState>, "postComposerRef" | "feedAlbumInputRef" | "pendingPost" | "feedCheckInOpen" | "feedCheckInLocation" | "setFeedCheckInLocation" | "setFeedCheckInOpen" | "feedComposerOpen">;
const draftFields = ["createPost", "editingPost", "postBackground", "postText", "setPostText", "postAttachments", "setPostAttachments", "showPostBackgrounds", "setShowPostBackgrounds", "setPostVisibility", "postTopic", "setPostTopic", "postPlace", "setPostPlace", "setPostBackground"] as const;
type Draft = Pick<ReturnType<typeof useFeedMutationRuntime>, typeof draftFields[number] | "postEditBusy" | "postTaggedFriends" | "setPostTaggedFriends" | "postFeelingId" | "setPostFeelingId" | "postRating" | "setPostRating" | "postTip" | "setPostTip" | "postTrip" | "setPostTrip" | "postVisibility" | "postSubmitError">;

/** Feed and profile share one composer contract and its visibility rules. */
export function createPostComposerBindings({ ui, draft, media, name, ...presenter }: Omit<PresenterProps, "props" | "feedComposerOpen"> & {
  ui: Ui;
  draft: Draft;
  media: Pick<ComposerProps, "addFeedFiles" | "mediaUploading" | "uploadProgress">;
  name: string;
}): PresenterProps {
  return {
    ...presenter,
    feedComposerOpen: ui.feedComposerOpen,
    props: {
      ...pickViewProps(draft, draftFields),
      ...pickViewProps(ui, ["postComposerRef", "feedAlbumInputRef", "pendingPost"]),
      ...media,
      name,
      editBusy: draft.postEditBusy,
      taggedFriends: draft.postTaggedFriends,
      setTaggedFriends: draft.setPostTaggedFriends,
      feelingId: draft.postFeelingId,
      setFeelingId: draft.setPostFeelingId,
      rating: draft.postRating,
      setRating: draft.setPostRating,
      tip: draft.postTip,
      setTip: draft.setPostTip,
      trip: draft.postTrip,
      setTrip: draft.setPostTrip,
      postVisibility: draft.editingPost?.communityId ? "private" : draft.postTopic !== null ? "public" : draft.postVisibility,
      submitError: draft.postSubmitError,
      checkInOpen: ui.feedCheckInOpen,
      checkInLocation: ui.feedCheckInLocation,
      setCheckInLocation: ui.setFeedCheckInLocation,
      setCheckInOpen: ui.setFeedCheckInOpen,
    },
  };
}