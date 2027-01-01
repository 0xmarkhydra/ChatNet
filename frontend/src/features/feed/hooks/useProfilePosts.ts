import { useEffect, useRef, type Dispatch, type RefObject, type SetStateAction } from "react";
import { useLatest } from "../../../shared/hooks/useLatest";
import { useApi } from "../../../shared/context/ApiContext";
import { useSession } from "../../../shared/context/SessionContext";
import { mergeById } from "../../../shared/utils/optimistic";
import { appendUniquePosts, nextLegacyPostBefore } from "../utils/feedRequestState";
import { listMyPosts } from "../api/posts";
import { FEED_PAGE_SIZE, type Post } from "../types";

export type UseProfilePostsDeps = {
  timelineVisible: boolean;
  headingRef: RefObject<HTMLHeadingElement | null>;
  feedRevisionRef: RefObject<number>;
  profileLoadSequenceRef: RefObject<number>;
  profilePagingBusyRef: RefObject<boolean>;
  setProfileHasMore: Dispatch<SetStateAction<boolean>>;
  setProfilePosts: Dispatch<SetStateAction<Post[]>>;
  setProfilePostsBusy: Dispatch<SetStateAction<boolean>>;
  setProfilePostsError: Dispatch<SetStateAction<string>>;
};

/** Pages through the signed-in user's own posts for the profile timeline. */
export function useProfilePosts({
  timelineVisible,
  headingRef,
  feedRevisionRef,
  profileLoadSequenceRef,
  profilePagingBusyRef,
  setProfileHasMore,
  setProfilePosts,
  setProfilePostsBusy,
  setProfilePostsError,
}: UseProfilePostsDeps) {
  const { session, sessionRef } = useSession();
  const { apiFetch } = useApi();
  const pageRef = useRef<{ sessionId: string; username: string; before: number | null; paged: boolean } | null>(null);
  async function loadProfilePosts(more = false, force = false) {
    if (!session || profilePagingBusyRef.current) return;
    const sessionId = session.sessionId;
    const username = session.user.username;
    let page = pageRef.current;
    if (!page || page.sessionId !== sessionId || page.username !== username) {
      page = { sessionId, username, before: null, paged: false };
      pageRef.current = page;
    }
    // Local post edits or deletions must not change the server pagination position.
    const previousBefore = more ? page.before : null;
    if (more && previousBefore === null && !force) return;
    const append = more && previousBefore !== null;
    const sequence = ++profileLoadSequenceRef.current;
    const revision = feedRevisionRef.current;
    const before = previousBefore ?? 0;
    profilePagingBusyRef.current = true;
    setProfilePostsBusy(true);
    setProfilePostsError("");
    try {
      const response = await listMyPosts(apiFetch, { before, force });
      if (!response.ok)
        throw new Error("Không tải được dòng thời gian. Hãy thử lại.");
      const data = (await response.json()) as Post[];
      if (
        sessionRef.current?.sessionId !== sessionId ||
        pageRef.current !== page ||
        sessionRef.current?.user.username !== username ||
        sequence !== profileLoadSequenceRef.current
      )
        return;
      if (revision !== feedRevisionRef.current)
        throw new Error(
          "Dòng thời gian vừa thay đổi. Hãy tải lại để cập nhật.",
        );
      if (
        !Array.isArray(data) ||
        data.some(
          (post) =>
            !Number.isSafeInteger(post.id) ||
            post.id <= 0 ||
            post.author !== sessionRef.current?.user.username,
        )
      ) {
        throw new Error("Dữ liệu dòng thời gian không hợp lệ. Hãy tải lại.");
      }
      if (append) {
        setProfilePosts(current => data.reduce((items, post) => mergeById(items, post), current));
      } else {
        const head = appendUniquePosts([], data);
        setProfilePosts(current => force ? head : appendUniquePosts(head, current));
      }
      if (append || force || !page.paged) {
        page.before = data.length === FEED_PAGE_SIZE
          ? nextLegacyPostBefore(data, previousBefore)
          : null;
        page.paged = append;
        setProfileHasMore(page.before !== null);
      }
    } catch (error) {
      if (
        sessionRef.current?.sessionId === sessionId &&
        sessionRef.current.user.username === username &&
        pageRef.current === page &&
        sequence === profileLoadSequenceRef.current
      ) {
        setProfilePostsError(
          error instanceof Error
            ? error.message
            : "Không tải được dòng thời gian. Hãy thử lại.",
        );
      }
    } finally {
      if (sequence === profileLoadSequenceRef.current) {
        profilePagingBusyRef.current = false;
        if (sessionRef.current?.sessionId === sessionId && sessionRef.current.user.username === username)
          setProfilePostsBusy(false);
      }
    }
  }

  const loadProfilePostsRef = useLatest(loadProfilePosts);
  const sessionId = session.sessionId;
  const profileUsername = session.user.username;
  useEffect(() => () => {
    if (pageRef.current?.sessionId === sessionId && pageRef.current.username === profileUsername)
      pageRef.current = null;
  }, [sessionId, profileUsername]);
  useEffect(() => {
    if (!timelineVisible || !sessionId) return;
    void loadProfilePostsRef.current();
    headingRef.current?.focus({ preventScroll: true });
    const sequence = profileLoadSequenceRef;
    const pagingBusy = profilePagingBusyRef;
    return () => {
      ++sequence.current;
      pagingBusy.current = false;
      setProfilePostsBusy(false);
    };
  }, [
    timelineVisible, sessionId, profileUsername,
    loadProfilePostsRef, headingRef, profileLoadSequenceRef, profilePagingBusyRef, setProfilePostsBusy,
  ]);

  return {
    loadProfilePosts,
  };
}
