import { useMemo, type Dispatch, type RefObject, type SetStateAction } from "react";
import { useLatest } from "../../../shared/hooks/useLatest";
import { createSessionMutationEngine } from "../../../shared/lib/mutationEngine";
import { createCommentMutationQueue } from "../utils/commentMutationQueue";
import { useApi } from "../../../shared/context/ApiContext";
import { useNotice } from "../../../shared/context/NoticeContext";
import { useSession } from "../../../shared/context/SessionContext";
import { changeComment, changeCommentLike, reportComment, submitComment } from "../api/comments";
import type { FeedComment } from "../components/FeedDiscussion";
import type { MediaAttachment } from "../../../shared/utils/media";
import type { Post } from "../types";
import { patchPostCaches, patchPostComments } from "../utils/postCacheMutation";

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
}: UsePostCommentsDeps) {
  const { session, sessionRef } = useSession();
  const { apiFetch } = useApi();
  const { setNotice } = useNotice();
  const visit = useMemo(() => ({ sessionId: session.sessionId, queue: createCommentMutationQueue() }), [session.sessionId]);
  const latestVisit = useLatest(visit);
  const isCurrent = () => latestVisit.current === visit && sessionRef.current?.sessionId === visit.sessionId;
  const engine = useMemo(() => createSessionMutationEngine(), []);
  function enqueue<T>(postId: number, work: () => Promise<T>) {
    return visit.queue.run(postId, async () => {
      if (!isCurrent()) throw new Error("Phiên đăng nhập đã thay đổi.");
      return work();
    });
  }
  const caches = { setPosts, setSavedPosts, setProfilePosts, followingFeed, postSearch, patchRoutedPost };
  async function manageFeedComment(
    post: Post,
    commentId: number,
    method: "PATCH" | "DELETE",
    content?: string,
  ) {
    return enqueue(post.id, async () => {
      const updated = await engine.runOptimistic(`feed:comment:${visit.sessionId}:${post.id}:${commentId}:${method}`, {
        isCurrent,
        preview: () => {},
        request: async () => {
          const response = await changeComment(apiFetch, post.id, commentId, method, content);
          if (!response.ok) {
            const data = await response.json().catch(() => ({})) as { error?: string };
            throw new Error(data.error || "Không cập nhật được bình luận");
          }
          const value = await response.json() as Post;
          if (value?.id !== post.id || !Array.isArray(value.comments))
            throw new Error("Không cập nhật được bình luận");
          return value;
        },
        commit: value => {
          ++feedRevisionRef.current;
          patchPostCaches(caches, post.id, current => patchPostComments(current, value));
          setNotice(method === "PATCH" ? "Đã sửa bình luận." : "Đã xóa bình luận.", "success");
        },
        // A timeout may happen after PATCH/DELETE is committed. Never auto-retry.
        rollback: () => {},
      });
      return updated.comments;
    });
  }
  async function reportFeedComment(commentId: number, reason: string) {
    if (!isCurrent()) throw new Error("Phiên đăng nhập đã thay đổi.");
    const response = await reportComment(apiFetch, commentId, reason);
    if (!isCurrent()) throw new Error("Phiên đăng nhập đã thay đổi.");
    if (!response.ok) throw new Error("Không thể gửi báo cáo bình luận.");
    setNotice("Đã gửi báo cáo bình luận.", "success");
  }
  async function addComment(post: Post, content: string, parentId?: number, attachments?: MediaAttachment[]) {
    const key = `feed:comment:${visit.sessionId}:${post.id}`;
    const locks = actionLocks.current;
    if (locks.has(key)) throw new Error("Bình luận đang được gửi.");
    locks.add(key);
    ++feedRevisionRef.current;
    try {
      const updated = await engine.runFeedCreate(key, {
        feedScope: { accountId: session.user.id, sessionId: visit.sessionId },
        isCurrent,
        preview: () => setPendingComments(current => ({
          ...current,
          [post.id]: {
            id: -1, parentId, author: name,
            authorDisplayName: session?.user.displayName,
            content, attachments, createdAt: new Date().toISOString(),
          },
        })),
        request: (idempotencyKey, withReplay) => enqueue(post.id, async () => {
          const response = await submitComment(withReplay(apiFetch), post.id, content, parentId, attachments, idempotencyKey);
          if (!response.ok) throw new Error(
            "Chưa xác nhận được bình luận. Bản nháp được giữ lại; kiểm tra bài viết trước khi gửi lại.",
          );
          const updated = (await response.json()) as Post;
          if (updated?.id !== post.id || !Array.isArray(updated.comments))
            throw new Error("Phản hồi không hợp lệ. Bản nháp được giữ lại.");
          return updated;
        }),
        commit: updated => patchPostCaches(caches, post.id, current => patchPostComments(current, updated)),
        // Never auto-retry on a lost ACK; retain the draft for review.
        rollback: () => {},
      });
      return updated.comments;
    } finally {
      locks.delete(key);
      if (isCurrent()) {
        ++feedRevisionRef.current;
        setPendingComments(current => {
          const next = { ...current };
          delete next[post.id];
          return next;
        });
      }
    }
  }

  async function setCommentLike(post: Post, commentId: number, liked: boolean) {
    if (!isCurrent()) return;
    const key = `feed:comment-like:${visit.sessionId}:${post.id}:${commentId}`;
    const locks = actionLocks.current;
    if (locks.has(key)) throw new Error("Bình luận đang được cập nhật.");
    locks.add(key);
    ++feedRevisionRef.current;
    try {
      return await enqueue(post.id, () => engine.runOptimistic(key, {
        isCurrent,
        // The comment list may be paginated; do not predict counts from a
        // partial snapshot before the server supplies the authoritative row.
        preview: () => {},
        request: async () => {
          const response = await changeCommentLike(apiFetch, post.id, commentId, liked);
          if (!response.ok) throw new Error("Không cập nhật được lượt thích. Hãy thử lại.");
          const updated = (await response.json()) as Post;
          if (updated?.id !== post.id || !Array.isArray(updated.comments) ||
              updated.comments.find(comment => comment.id === commentId)?.liked !== liked)
            throw new Error("Chưa xác nhận được lượt thích. Hãy thử lại.");
          return updated;
        },
        commit: updated => {
          const confirmed = updated.comments.find(comment => comment.id === commentId)!;
          patchPostCaches(caches, post.id, current => ({
            ...current,
            comments: current.comments.map(comment => comment.id === commentId
              ? { ...comment, liked: confirmed.liked, likes: confirmed.likes } : comment),
          }));
        },
        // After lost ACK, avoid issuing a second PUT/DELETE automatically.
        rollback: () => {},
      })).then(updated => updated.comments);
    } finally {
      locks.delete(key);
      if (isCurrent()) ++feedRevisionRef.current;
    }
  }

  return {
    addComment,
    setCommentLike,
    manageFeedComment,
    reportFeedComment,
  };
}