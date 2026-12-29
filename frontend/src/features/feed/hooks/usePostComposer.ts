import { useScopedState } from '@/shared/hooks/useScopedState'
import { useMemo, useRef, useState } from "react";
import { useLatest } from "../../../shared/hooks/useLatest";
import { createSessionMutationEngine } from "../../../shared/lib/mutationEngine";
import { useUiTranslation } from '@/shared/i18n/locale';
import type { Dispatch, FormEvent, RefObject, SetStateAction } from "react";
import { useApi } from "../../../shared/context/ApiContext";
import { useNotice } from "../../../shared/context/NoticeContext";
import { useSession } from "../../../shared/context/SessionContext";
import type { Tab } from "../../../shared/types/navigation";
import type { MediaAttachment } from "../../../shared/utils/media";
import type { FriendConnection } from "../../contacts";
import { patchPost, submitPost } from "../api/posts";
import type { Post } from "../types";
import { parsePostExtras } from "../utils/postExtras";
import { validatePostDraft } from "../utils/postDraftValidation";
import { editComposerFor } from "../utils/postEditComposer";
import { capturePublicPostLocation } from "../utils/publicPostLocation";

export type TaggedFriend = { id: number; username: string; displayName: string };

export type PostDraftSnapshot = {
  text: string;
  place?: Post["place"];
  topic: string[] | null;
  tags: TaggedFriend[];
  feelingId: string;
  rating: string;
  tip: string;
  trip: string;
  visibility: "public" | "friends" | "private";
  background: string;
  showBackgrounds: boolean;
  attachments: MediaAttachment[];
  checkInOpen: boolean;
  location: string;
};

export type UsePostComposerDeps = {
  actionLocks: RefObject<Set<string>>;
  feedCheckInLocation: string;
  feedCheckInOpen: boolean;
  feedRevisionRef: RefObject<number>;
  friends: FriendConnection[];
  mediaUploading: "chat" | "feed" | "story" | "profile" | null;
  name: string;
  pendingPost: Post | null;
  setFeedCheckInLocation: Dispatch<SetStateAction<string>>;
  setFeedCheckInOpen: Dispatch<SetStateAction<boolean>>;
  setFeedComposerOpen: Dispatch<SetStateAction<boolean>>;
  setPendingPost: Dispatch<SetStateAction<Post | null>>;
  setPosts: Dispatch<SetStateAction<Post[]>>;
  setProfileComposerOpen: Dispatch<SetStateAction<boolean>>;
  setProfilePosts: Dispatch<SetStateAction<Post[]>>;
  syncFeedPost: (updated: Post) => void;
  tab: Tab;
  profileTimelineVisible: boolean;
};

/** Owns the post draft (text, tags, feeling, audience, media) and publishes or edits a post. */
export function usePostComposer({
  actionLocks,
  feedCheckInLocation,
  feedCheckInOpen,
  feedRevisionRef,
  friends,
  mediaUploading,
  name,
  pendingPost,
  setFeedCheckInLocation,
  setFeedCheckInOpen,
  setFeedComposerOpen,
  setPendingPost,
  setPosts,
  setProfileComposerOpen,
  setProfilePosts,
  syncFeedPost,
  tab,
  profileTimelineVisible,
}: UsePostComposerDeps) {
  const { session, sessionRef } = useSession();
  const { apiFetch } = useApi();
  const { setNotice } = useNotice();
  const trUi = useUiTranslation();
  const visit = useMemo(() => ({ sessionId: session?.sessionId }), [session?.sessionId]);
  const latestVisit = useLatest(visit);
  const engine = useMemo(() => createSessionMutationEngine(), []);
  const isCurrent = () => latestVisit.current === visit && sessionRef.current?.sessionId === visit.sessionId;
  const [postText, setPostText] = useState("");
  const [postSubmitError, setPostSubmitError] = useState("");
  const [postPlace, setPostPlace] = useScopedState<Post["place"]>(session?.sessionId ?? "", undefined);
  const [postTopic, setPostTopic] = useState<string[] | null>(null);
  const [postTaggedFriends, setPostTaggedFriends] = useState<TaggedFriend[]>([]);
  const [postFeelingId, setPostFeelingId] = useState("");
  const [postRating, setPostRating] = useState("");
  const [postTip, setPostTip] = useState("");
  const [postTrip, setPostTrip] = useState("");
  const [postVisibility, setPostVisibility] = useState<
    "public" | "friends" | "private"
  >("public");
  const [postBackground, setPostBackground] = useState("");
  const [showPostBackgrounds, setShowPostBackgrounds] = useState(false);
  const [postAttachments, setPostAttachments] = useState<MediaAttachment[]>([]);
  const [editingPost, setEditingPost] = useState<Post | null>(null);
  const [postEditBusy, setPostEditBusy] = useState(false);
  const draftBeforeEdit = useRef<PostDraftSnapshot | null>(null);
  const [lastCheckIn, setLastCheckIn] = useScopedState(session?.sessionId ?? "", 0);
  function openPlaceCheckIn(place: NonNullable<Post["place"]>) {
    if (pendingPost || postEditBusy || mediaUploading || editingPost || postText.trim() ||
        postAttachments.length || postTaggedFriends.length || postFeelingId || postBackground || postTopic?.length ||
        (feedCheckInOpen && feedCheckInLocation && (postPlace?.id !== place.id || postVisibility !== "public"))) {
      setNotice(trUi("discover.draftBusy"), "error");
      return;
    }
    setPostSubmitError("");
    setPostTopic(null);
    setPostPlace(place);
    setFeedCheckInLocation(place.name);
    setFeedCheckInOpen(true);
    setPostVisibility("public");
    setFeedComposerOpen(true);
  }
  function openEditPost(post: Post) {
      if (post.author !== name || pendingPost || postEditBusy || mediaUploading) return;
      const extras = parsePostExtras(post.content);
      draftBeforeEdit.current = {
        text: postText,
        topic: postTopic,
        place: postPlace,
        tags: [...postTaggedFriends],
        feelingId: postFeelingId,
        rating: postRating,
        tip: postTip,
        trip: postTrip,
        visibility: postVisibility,
        background: postBackground,
        showBackgrounds: showPostBackgrounds,
        attachments: [...postAttachments],
        checkInOpen: feedCheckInOpen,
        location: feedCheckInLocation,
      };
      setEditingPost(post);
      setPostPlace(post.place);
      setPostTopic(post.topics?.length ? post.topics : post.topic ? [post.topic] : null);
      setPostSubmitError("");
      setPostText(extras.caption);
      setPostTaggedFriends(extras.taggedUsernames.map((username, index) => {
        const friend = friends.find(item => item.username === username);
        return { id: friend?.id ?? -(index + 1), username,
          displayName: friend?.displayName || username };
      }));
      setPostFeelingId(extras.feelingId);
      setPostRating(extras.rating);
      setPostTip(extras.tip);
      setPostTrip(extras.trip);
      setFeedCheckInLocation(post.place?.name ?? extras.location);
      setFeedCheckInOpen(Boolean(post.place || extras.location));
      setPostVisibility(post.visibility || "public");
      setPostBackground(post.background || "");
      setShowPostBackgrounds(false);
      setPostAttachments(post.attachments || []);
      if (editComposerFor(tab, profileTimelineVisible) === "profile") setProfileComposerOpen(true);
      else setFeedComposerOpen(true);
    }
  function restoreDraftAfterEdit() {
      const previous = draftBeforeEdit.current;
      if (previous) {
        setPostText(previous.text);
        setPostTopic(previous.topic);
        setPostPlace(previous.place);
        setPostTaggedFriends(previous.tags);
        setPostFeelingId(previous.feelingId);
        setPostRating(previous.rating);
        setPostTip(previous.tip);
        setPostTrip(previous.trip);
        setPostVisibility(previous.visibility);
        setPostBackground(previous.background);
        setShowPostBackgrounds(previous.showBackgrounds);
        setPostAttachments(previous.attachments);
        setFeedCheckInOpen(previous.checkInOpen);
        setFeedCheckInLocation(previous.location);
      }
      draftBeforeEdit.current = null;
      setEditingPost(null);
      setPostSubmitError("");
    }
  async function createPost(event: FormEvent) {
      event.preventDefault();
      const createKey = `feed:create:${session?.sessionId ?? "unauthenticated"}`;
      if (!session || pendingPost || actionLocks.current.has(createKey) || postEditBusy || mediaUploading) return;
      const draft = validatePostDraft({
        caption: postText, checkInOpen: feedCheckInOpen, checkInLocation: feedCheckInLocation,
        taggedUsernames: postTaggedFriends.map(friend => friend.username), feelingId: postFeelingId,
        rating: postRating, tip: postTip, trip: postTrip,
        requirePlace: !editingPost?.communityId && (postTopic !== null || postVisibility === "public"),
        attachmentCount: postAttachments.length, topics: postTopic,
      });
      if (!draft.hasContent) return;
      setPostSubmitError("");
      if (draft.missingLocation) {
        setPostSubmitError("Vui lòng nhập địa điểm check-in.");
        return;
      }
      if (draft.missingPlace) {
        setPostSubmitError(trUi("feed.experiencePlaceRequired"));
        return;
      }
      if (draft.overLimit) {
        setPostSubmitError("Nội dung và địa điểm vượt quá 5.000 ký tự.");
        return;
      }
      if (draft.invalidTopics) { setPostSubmitError(trUi('feed.topicPlaceholder')); return; }
      const content = draft.content;
      const attachments = postAttachments;
      const topics = postTopic ?? undefined;
      const visibility = editingPost?.communityId ? "private" : topics?.length ? "public" : postVisibility;
      const place = visibility === "public" && feedCheckInOpen && postPlace?.name === feedCheckInLocation.trim() ? postPlace : undefined;
      const background = postBackground;
      const sessionId = session.sessionId;
      if (editingPost) {
        const key = `feed:edit:${sessionId}:${editingPost.id}`;
        if (actionLocks.current.has(key)) return;
        actionLocks.current.add(key);
        setPostEditBusy(true);
        try {
          const publishLocation = visibility === 'public' && editingPost.visibility && editingPost.visibility !== 'public' ? await capturePublicPostLocation() : undefined;
          if (!isCurrent()) return;
          const updated = await engine.runOptimistic(`feed:edit:${sessionId}:${editingPost.id}`, {
            isCurrent,
            preview: () => {},
            request: async () => {
              const response = await patchPost(apiFetch, editingPost.id, { content, visibility, background, publishLocation, placeId: place?.id ?? "" });
              const value = await response.json().catch(() => null) as (Post & { error?: string }) | null;
              if (!response.ok || !value || value.id !== editingPost.id)
                throw new Error(value?.error || "Không cập nhật được bài viết.");
              return value;
            },
            commit: () => {},
            // PATCH may have committed before losing its ACK; retain draft for review.
            rollback: () => {},
          });
          if (!isCurrent()) return;
          syncFeedPost(updated);
          restoreDraftAfterEdit();
          setFeedComposerOpen(false);
          setProfileComposerOpen(false);
          setNotice("Đã cập nhật bài viết.", "success");
        } catch (error) {
          if (isCurrent()) {
            setPostSubmitError(error instanceof Error ? error.message : "Không cập nhật được bài viết.");
          }
        } finally {
          actionLocks.current.delete(key);
          if (isCurrent()) setPostEditBusy(false);
        }
        return;
      }
      actionLocks.current.add(createKey);
      ++feedRevisionRef.current;
      try {
        const post = await engine.runFeedCreate(`feed:create:${sessionId}`, {
          feedScope: { accountId: session.user.id, sessionId },
          isCurrent,
          preview: () => setPendingPost({
            id: -1, place, topics, topic: topics?.[0],
            author: name, authorDisplayName: session?.user.displayName,
            content, visibility, background, attachments,
            likes: 0, liked: false, comments: [],
            createdAt: new Date().toISOString(),
          }),
          request: async (idempotencyKey, withReplay) => {
            const newsfeedPhoto = (tab === 'feed' || tab === 'discover') && attachments.some(item => item.kind === 'image');
            const cameraCapturedAt = newsfeedPhoto && attachments.length === 1 ? attachments[0].feedCameraCapturedAt : undefined;
            const photoSource = newsfeedPhoto ? (cameraCapturedAt ? 'camera' : 'library') : undefined;
            const publishLocation = visibility === 'public' || newsfeedPhoto ? await capturePublicPostLocation() : undefined;
            if (!isCurrent())
              throw new Error("Phiên đăng nhập đã thay đổi.");
            const response = await submitPost(withReplay(apiFetch), { content, attachments, visibility, background, publishLocation, placeId: place?.id, topics, photoSource, cameraCapturedAt }, idempotencyKey);
            const value = await response.json().catch(() => null) as (Post & { error?: string }) | null;
            if (!response.ok || !value || !Number.isSafeInteger(value.id) || value.id <= 0)
              throw new Error(value?.error || "Không đăng được bài viết");
            return value;
          },
          commit: () => {},
          // Keep the draft on uncertain ACK; never automatically replay a create.
          rollback: () => {},
        });
        if (!isCurrent()) return;
        setPosts((current) => [
          post,
          ...current.filter((item) => item.id !== post.id),
        ]);
        setProfilePosts((current) => [
          post,
          ...current.filter((item) => item.id !== post.id),
        ]);
        if (place) setLastCheckIn(post.id);
        setPostText("");
        setPostTopic(null);
        setPostPlace(undefined);
        setPostTaggedFriends([]);
        setPostFeelingId("");
        setPostRating("");
        setPostTip("");
        setPostTrip("");
        setPostAttachments([]);
        setPostBackground("");
        setShowPostBackgrounds(false);
        setProfileComposerOpen(false);
        setFeedComposerOpen(false);
        setFeedCheckInOpen(false);
        setFeedCheckInLocation("");
        setNotice("Đã đăng bài viết.", "success");
      } catch (error) {
        if (isCurrent()) {
          const message =
            error instanceof Error
              ? error.message
              : "Không đăng được bài viết. Bản nháp được giữ lại.";
          setPostSubmitError(message);
          setNotice(message, "error");
        }
      } finally {
        actionLocks.current.delete(createKey);
        if (isCurrent()) {
          ++feedRevisionRef.current;
          setPendingPost(null);
        }
      }
    }

  return {
    createPost,
    draftBeforeEdit,
    editingPost,
    openEditPost,
    openPlaceCheckIn,
    lastCheckIn,
    postAttachments,
    postBackground,
    postEditBusy,
    postFeelingId,
    postRating,
    postTip,
    postTrip,
    postTaggedFriends,
    postText,
    postSubmitError,
    setPostSubmitError,
    postVisibility,
    postTopic,
    setPostTopic,
    postPlace,
    setPostPlace,
    restoreDraftAfterEdit,
    setEditingPost,
    setPostAttachments,
    setPostBackground,
    setPostEditBusy,
    setPostFeelingId,
    setPostRating,
    setPostTip,
    setPostTrip,
    setPostTaggedFriends,
    setPostText,
    setPostVisibility,
    setShowPostBackgrounds,
    showPostBackgrounds,
  };
}
