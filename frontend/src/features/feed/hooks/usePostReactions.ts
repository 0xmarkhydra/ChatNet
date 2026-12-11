import { useMemo, type Dispatch, type RefObject, type SetStateAction } from "react";
import { useUiTranslation } from "@/shared/i18n/locale";
import { useLatest } from "../../../shared/hooks/useLatest";
import { createSessionMutationEngine } from "../../../shared/lib/mutationEngine";
import { useApi } from "../../../shared/context/ApiContext";
import { useNotice } from "../../../shared/context/NoticeContext";
import { useSession } from "../../../shared/context/SessionContext";
import { reactToPost } from "../api/posts";
import type { Post } from "../types";
import { patchPostCaches } from "../utils/postCacheMutation";
import { nextPostReactionPreview } from "../utils/postReactionPreview";
import { readAuthoritativePostAfterFailure } from "../utils/postMutationReconciliation";

export type UsePostReactionsDeps = {
  actionLocks: RefObject<Set<string>>;
  feedRevisionRef: RefObject<number>;
  followingFeed: { patchPost: (id: number, update: (post: Post) => Post) => void };
  postSearch: { patchPost: (id: number, update: (post: Post) => Post) => void };
  patchRoutedPost: (id: number, update: (post: Post) => Post) => void;
  refreshPosts: () => Promise<void>;
  setLikePreviews: Dispatch<SetStateAction<Record<number, boolean>>>;
  setPosts: Dispatch<SetStateAction<Post[]>>;
  setProfilePosts: Dispatch<SetStateAction<Post[]>>;
  setSavedPosts: Dispatch<SetStateAction<Post[]>>;
};

/** Likes and emoji reactions on posts, with optimistic preview. */
export function usePostReactions({
  actionLocks,
  feedRevisionRef,
  followingFeed,
  postSearch,
  patchRoutedPost,
  refreshPosts,
  setLikePreviews,
  setPosts,
  setProfilePosts,
  setSavedPosts,
}: UsePostReactionsDeps) {
  const { session, sessionRef } = useSession();
  const { apiFetch } = useApi();
  const { setNotice } = useNotice();
  const trUi = useUiTranslation();
  const visit = useMemo(() => ({ sessionId: session?.sessionId }), [session?.sessionId]);
  const latestVisit = useLatest(visit);
  const isCurrent = () => latestVisit.current === visit && sessionRef.current?.sessionId === visit.sessionId;
  const engine = useMemo(() => createSessionMutationEngine(), []);
  async function like(post: Post, emoji = "👍") {
      const sessionId = session?.sessionId;
      if (!sessionId || !isCurrent()) return;
      const key = `feed:like:${sessionId}:${post.id}`;
      const locks = actionLocks.current;
      if (locks.has(key)) return;
      locks.add(key);
      ++feedRevisionRef.current;
      let needsRefresh = false;
      const caches = { setPosts, setSavedPosts, setProfilePosts, followingFeed, postSearch, patchRoutedPost };
      const patchReaction = (updated: Post) => {
        patchPostCaches(caches, post.id, current => ({
          ...current, liked: updated.liked, likes: updated.likes,
          myReaction: updated.myReaction, reactions: updated.reactions,
        }));
      };
      try {
        await engine.runOptimistic(key, {
          isCurrent,
          preview: () => setLikePreviews(current => ({ ...current, [post.id]: nextPostReactionPreview(post, emoji) })),
          request: async () => {
            const response = await reactToPost(apiFetch, post.id, emoji);
            const updated = (await response.json()) as Post & { error?: string };
            if (!response.ok || updated?.id !== post.id ||
                typeof updated.liked !== "boolean" || !Number.isFinite(updated.likes))
              throw new Error(updated?.error || "Không cập nhật được lượt thích.");
            return updated;
          },
          commit: patchReaction,
          // A toggle can succeed even when its ACK is lost. Only a GET may
          // resolve the final state; reverting blindly would be misleading.
          rollback: () => {},
        });
      } catch (error) {
        needsRefresh = true;
        if (isCurrent()) {
          let confirmed: Post | null = null;
          try {
            confirmed = await engine.reconcile({
              method: "POST",
              isCurrent,
              path: `/api/posts/${post.id}/${emoji === "👍" ? "like" : "reactions"}`,
              read: () => readAuthoritativePostAfterFailure(apiFetch, post.id),
              commit: value => { if (value) patchReaction(value); },
            });
          } catch { /* stale session or GET unavailable */ }
          if (isCurrent()) {
            if (confirmed) {
              needsRefresh = false;
              const expected = (post.myReaction || (post.liked ? "👍" : "")) === emoji ? "" : emoji;
              const actual = confirmed.liked ? (confirmed.myReaction || "👍") : "";
              setNotice(actual === expected
                ? trUi("feed.reactionVerified")
                : trUi("feed.reactionUnconfirmed"),
                actual === expected ? "success" : "error");
            } else {
              setNotice(error instanceof Error ? error.message : trUi("feed.reactionVerifyFailed"), "error");
            }
          }
        }
      } finally {
        // Always release the old request lock, but never mutate a new visit.
        locks.delete(key);
        if (isCurrent()) {
          ++feedRevisionRef.current;
          setLikePreviews((current) => {
            const next = { ...current };
            delete next[post.id];
            return next;
          });
          if (needsRefresh) void refreshPosts();
        }
      }
    }

  return {
    like,
  };
}