import { expect, it, vi } from "vitest";
import { createPostComposerBindings } from "./createPostComposerBindings";
import type { Post } from "../types";

it("preserves composer visibility precedence, refs, check-in and upload controls", () => {
  const post: Post = { id: 7, author: "me", content: "", createdAt: "", likes: 0, liked: false, comments: [] };
  const options: Parameters<typeof createPostComposerBindings>[0] = {
    ui: {
      postComposerRef: { current: null }, feedAlbumInputRef: { current: null },
      pendingPost: null, feedCheckInOpen: true, feedCheckInLocation: "Hanoi",
      setFeedCheckInLocation: vi.fn(), setFeedCheckInOpen: vi.fn(), feedComposerOpen: true,
    },
    draft: {
      postPlace: { id: "vn-01", name: "Hà Nội" }, setPostPlace: vi.fn(),
      createPost: vi.fn(), editingPost: null, postBackground: "", postText: "draft", setPostText: vi.fn(),
      postAttachments: [], setPostAttachments: vi.fn(), showPostBackgrounds: false, setShowPostBackgrounds: vi.fn(),
      setPostVisibility: vi.fn(), postTopic: null, setPostTopic: vi.fn(), setPostBackground: vi.fn(),
      postEditBusy: false, postTaggedFriends: [], setPostTaggedFriends: vi.fn(), postFeelingId: "", setPostFeelingId: vi.fn(),
      postRating: "", setPostRating: vi.fn(), postTip: "", setPostTip: vi.fn(), postTrip: "", setPostTrip: vi.fn(),
      postVisibility: "friends", postSubmitError: "retry",
    },
    media: { addFeedFiles: vi.fn(), mediaUploading: "feed", uploadProgress: { loaded: 1, total: 2 } },
    name: "me", friends: [], profileComposerOpen: false, cancelUpload: vi.fn(),
  };
  const value = createPostComposerBindings(options);
  expect(value.props.postVisibility).toBe("friends");
  expect(value.props.postComposerRef).toBe(options.ui.postComposerRef);
  expect(value.props.checkInLocation).toBe("Hanoi");
  expect(value.props.setCheckInLocation).toBe(options.ui.setFeedCheckInLocation);
  expect(value.props.submitError).toBe("retry");
  expect(value.props.uploadProgress).toBe(options.media.uploadProgress);
  expect(value.feedComposerOpen).toBe(true);
  expect(value.cancelUpload).toBe(options.cancelUpload);
  expect(createPostComposerBindings({ ...options, draft: { ...options.draft, postTopic: ["topic"] } }).props.postVisibility).toBe("public");
  expect(createPostComposerBindings({ ...options, draft: { ...options.draft, editingPost: { ...post, communityId: 3 }, postTopic: ["topic"] } }).props.postVisibility).toBe("private");
});