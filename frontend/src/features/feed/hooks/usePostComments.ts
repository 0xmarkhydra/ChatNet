import type { Dispatch, RefObject, SetStateAction } from "react";
import { useApi } from "../../../shared/context/ApiContext";
import { useNotice } from "../../../shared/context/NoticeContext";
import { useSession } from "../../../shared/context/SessionContext";
import { changeComment, changeCommentLike, reportComment, submitComment } from "../api/comments";
import type { FeedComment } from "../components/FeedDiscussion";
import type { MediaAttachment } from "../../../shared/utils/media";
import type { Post } from "../types";

export type UsePostCommentsDeps = {
  actionLocks: RefObject<Set<string>>;
  patchRoutedPost?: (id: number, update: (post: Post) => Post) => void;
  feedRevisionRef: RefObject<number>;
  followingFeed: { syncPost: (post: Post) => void; patchPost: (id: number, update: (post: Post) => Post) => void };
  name: string;
  postSearch: { syncPost: (post: Post) => void; patchPost: (id: number, update: (post: Post) => Post) => void };
  setPendingComments: Dispatch<SetStateAction<Record<number, FeedComment>>>;
  setPosts: Dispatch<SetStateAction<Post[]>>;
  setProfilePosts: Dispatch<SetStateAction<Post[]>>;
  setSavedPosts: Dispatch<SetStateAction<Post[]>>;
  syncFeedPost: (updated: Post) => void;
};

/** Adds, edits, deletes and reports comments on posts. */
export function usePostComments({
  patchRoutedPost,
  actionLocks,
  feedRevisionRef,
  followingFeed,
  name,
  postSearch,
  setPendingComments,
  setPosts,
  setProfilePosts,
  setSavedPosts,
  syncFeedPost,
}: UsePostCommentsDeps) {
  const { session, sessionRef } = useSession();
  const { apiFetch } = useApi();
  const { setNotice } = useNotice();
  async function manageFeedComment(
      post: Post,
      commentId: number,
      method: "PATCH" | "DELETE",
      content?: string,
    ) {
      const sessionId = session?.sessionId;
      const response = await changeComment(apiFetch, post.id, commentId, method, content);
      if (!response.ok) {
        const data = (await response.json().catch(() => ({}))) as {
          error?: string;
        };
        throw new Error(data.error || "Không cập nhật được bình luận");
      }
      const updated = (await response.json()) as Post;
      if (sessionRef.current?.sessionId !== sessionId) return;
      syncFeedPost(updated);
      patchRoutedPost?.(post.id, () => updated);
      setNotice(
        method === "PATCH" ? "Đã sửa bình luận." : "Đã xóa bình luận.",
        "success",
      );
      return updated.comments;
    }
  async function reportFeedComment(commentId: number, reason: string) {
      const response = await reportComment(apiFetch, commentId, reason);
      if (!response.ok) throw new Error("Không thể gửi báo cáo bình luận.");
      setNotice("Đã gửi báo cáo bình luận.", "success");
    }
  async function addComment(post: Post, content: string, parentId?: number, attachments?: MediaAttachment[]) {
      const sessionId = session?.sessionId;
      const key = `feed:comment:${post.id}`;
      if (actionLocks.current.has(key))
        throw new Error("Bình luận đang được gửi.");
      actionLocks.current.add(key);
      ++feedRevisionRef.current;
      setPendingComments((current) => ({
        ...current,
        [post.id]: {
          id: -1,
          parentId,
          author: name,
          authorDisplayName: session?.user.displayName,
          content,
          attachments,
          createdAt: new Date().toISOString(),
        },
      }));
      try {
        const response = await submitComment(apiFetch, post.id, content, parentId, attachments);
        if (!response.ok)
          throw new Error(
            "Chưa xác nhận được bình luận. Bản nháp được giữ lại; kiểm tra bài viết trước khi gửi lại.",
          );
        const updated = (await response.json()) as Post;
        if (sessionRef.current?.sessionId !== sessionId) return;
        if (updated.id !== post.id || !Array.isArray(updated.comments))
          throw new Error("Phản hồi không hợp lệ. Bản nháp được giữ lại.");
        setPosts((current) =>
          current.map((item) =>
            item.id === updated.id
              ? { ...item, comments: updated.comments, commentCount: updated.comments.length }
              : item,
          ),
        );
        setSavedPosts((current) =>
          current.map((item) =>
            item.id === updated.id
              ? { ...item, comments: updated.comments, commentCount: updated.comments.length }
              : item,
          ),
        );
        setProfilePosts((current) =>
          current.map((item) =>
            item.id === updated.id
              ? { ...item, comments: updated.comments, commentCount: updated.comments.length }
              : item,
          ),
        );
        followingFeed.syncPost({ ...post, comments: updated.comments, commentCount: updated.comments.length });
        postSearch.syncPost({ ...post, comments: updated.comments, commentCount: updated.comments.length });
        patchRoutedPost?.(post.id, current => ({ ...current, comments: updated.comments, commentCount: updated.comments.length }));
        return updated.comments;
      } finally {
        if (sessionRef.current?.sessionId === sessionId) {
          ++feedRevisionRef.current;
          actionLocks.current.delete(key);
          setPendingComments((current) => {
            const next = { ...current };
            delete next[post.id];
            return next;
          });
        }
      }
    }

  async function setCommentLike(post: Post, commentId: number, liked: boolean) {
    const sessionId = session?.sessionId;
    if (!sessionId || sessionRef.current?.sessionId !== sessionId) return;
    const key = `feed:comment-like:${post.id}:${commentId}`;
    if (actionLocks.current.has(key))
      throw new Error("Bình luận đang được cập nhật.");

    actionLocks.current.add(key);
    ++feedRevisionRef.current;
    try {
      const response = await changeCommentLike(apiFetch, post.id, commentId, liked);
      if (sessionRef.current?.sessionId !== sessionId) return;
      if (!response.ok) throw new Error("Không cập nhật được lượt thích. Hãy thử lại.");
      const updated = (await response.json()) as Post;
      if (sessionRef.current?.sessionId !== sessionId) return;
      if (updated?.id !== post.id || !Array.isArray(updated.comments) ||
          updated.comments.find((comment) => comment.id === commentId)?.liked !== liked)
        throw new Error("Chưa xác nhận được lượt thích. Hãy thử lại.");
      const confirmed = updated.comments.find(comment => comment.id === commentId)!;
      const patch = (current: Post): Post => ({ ...current, comments: current.comments.map(comment => comment.id === commentId ? { ...comment, liked: confirmed.liked, likes: confirmed.likes } : comment) });
      const patchList = (current: Post[]) => current.map(item => item.id === post.id ? patch(item) : item);
      setPosts(patchList);
      setSavedPosts(patchList);
      setProfilePosts(patchList);
      followingFeed.patchPost(post.id, patch);
      postSearch.patchPost(post.id, patch);
      patchRoutedPost?.(post.id, patch);
      return updated.comments;
    } finally {
      actionLocks.current.delete(key);
      if (sessionRef.current?.sessionId === sessionId) ++feedRevisionRef.current;
    }
  }

  return {
    addComment,
    setCommentLike,
    manageFeedComment,
    reportFeedComment,
  };
}