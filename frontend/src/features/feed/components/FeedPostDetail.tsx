import PostCommentsPage from "./PostCommentsPage";
import { type Post, type CommentSortOrder } from "../types";
import type { ProfileMediaState } from "../../profile";
import { type Session } from "../../../shared/types/session";
import { type SetStateAction } from "react";
import { type ToastKind } from "../../../shared/utils/toast";
import type { Dispatch, ReactNode } from "react";

export type FeedPostDetailProps = {
  activePost: Post;
  pageMode?: boolean;
  detailCommentId?: number;
  apiFetch: (path: string, init?: RequestInit) => Promise<Response>;
  closeFeedPostDetails: () => void;
  commentSortOrder: CommentSortOrder;
  friendTaggedNames: { [k: string]: string; };
  like: (post: Post, emoji?: string) => Promise<void>;
  likePreviews: Record<number, boolean>;
  onReactionUsers: (post: Post, portalContainer?: HTMLElement) => void;
  name: string;
  onShareToChat?: (url: string) => void;
  onRepostChanged?: () => void;
  onOpenOriginal?: (id: number) => void;
  openEditPost: (post: Post) => void;
  openVisitor: (username: string) => void;
  postDiscussion: ReactNode | null;
  profileMedia: ProfileMediaState | null;
  removeFeedPost: (id: number) => void;
  session: Session;
  setCommentSortOrder: Dispatch<SetStateAction<CommentSortOrder>>;
  setNotice: (message: string, kind?: ToastKind) => void;
  syncFeedPost: (updated: Post) => void;
  targetLanguage: string;
  translationPreferencesLoaded: boolean;
};

export default function FeedPostDetail({
  activePost,
  pageMode,
  detailCommentId,
  apiFetch,
  closeFeedPostDetails,
  commentSortOrder,
  friendTaggedNames,
  like,
  likePreviews,
  onReactionUsers,
  name,
  openEditPost,
  onRepostChanged,
  onShareToChat,
  onOpenOriginal,
  openVisitor,
  postDiscussion,
  profileMedia,
  removeFeedPost,
  session,
  setCommentSortOrder,
  setNotice,
  syncFeedPost,
  targetLanguage,
  translationPreferencesLoaded,
}: FeedPostDetailProps) {
  return (
      <PostCommentsPage
            key={`${activePost.id}:${detailCommentId ?? 0}`}
            pageMode={pageMode}
            detailCommentId={detailCommentId}
            post={activePost}
            onClose={closeFeedPostDetails}
            username={name}
            ownDisplayName={profileMedia?.displayName || session.user.displayName || name}
            token={session.token}
            targetLanguage={translationPreferencesLoaded ? targetLanguage : ""}
            request={apiFetch}
            sortOrder={commentSortOrder}
            onSortChange={setCommentSortOrder}
            onDeleted={(id) => { removeFeedPost(id); closeFeedPostDetails(); if (activePost.repostKind) onRepostChanged?.(); }}
            onAuthorOpen={openVisitor}
            likeBusy={likePreviews[activePost.id] !== undefined}
            onLike={(post, emoji) => like(post, emoji)}
            onReactionUsers={onReactionUsers}
            onUpdated={syncFeedPost}
            onRepostChanged={onRepostChanged}
            onShareToChat={onShareToChat}
            onOpenOriginal={onOpenOriginal}
            onRepostRemoved={removeFeedPost}
            onEditPost={openEditPost}
            taggedNames={friendTaggedNames}
            onFeedback={(message, kind) => setNotice(message, kind)}
          >
            {postDiscussion}
          </PostCommentsPage>
  );
}