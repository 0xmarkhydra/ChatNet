import type { Dispatch, SetStateAction } from "react";
import { feedCommentPath, feedPostPath, feedPostIdFromPath } from "../../../shared/utils/feedPostPath";
import { useLocation, useNavigate } from "react-router-dom";
import type { Post } from "../types";
import type { FeedComment } from "../components/FeedDiscussion";
import { useScopedState } from "../../../shared/hooks/useScopedState";

export function usePostDetailNavigation({
  sessionId, setActivePostId, resolveAuthor,
}: {
  sessionId: string;
  resolveAuthor?: (id: number) => string | undefined;
  setActivePostId: Dispatch<SetStateAction<number | null>>;
}) {
  const location = useLocation();
  const navigate = useNavigate();
  const [focusedThread, setFocusedThread] = useScopedState<{ postId: number; rootId: number } | null>(sessionId, null);

  function openFeedPostDetails(id: number, username?: string) {
    if (!Number.isSafeInteger(id) || id <= 0) return;
    setActivePostId(null);
    if (feedPostIdFromPath(location.pathname) === id) return;
    const params = new URLSearchParams((location.pathname === "/" || location.pathname === "/feed") ? location.search : "");
    params.delete("post");
    params.delete("tab");
    navigate({ pathname: feedPostPath(id, username ?? resolveAuthor?.(id)), search: params.size ? "?" + params : "" }, { state: { threadReturnTo: location.pathname + location.search + location.hash } });
  }

  function closeFeedPostDetails() {
    setFocusedThread(null);
    setActivePostId(null);
    const params = new URLSearchParams(location.search);
    params.delete("post");
    params.delete("tab");
    const isPostPath = feedPostIdFromPath(location.pathname) !== null;
    if (isPostPath && params.get("ref") === "share") params.delete("ref");
    if (isPostPath || new URLSearchParams(location.search).has("post")) {
      const returnTo = `/${params.size ? `?${params}` : ""}${location.hash}`;
      navigate(returnTo, { replace: true, state: location.state });
      return returnTo;
    }
  }

  function openFeedCommentThread(postId: number, rootId?: number) {
    setFocusedThread(rootId === undefined ? null : { postId, rootId });
    openFeedPostDetails(postId);
  }

  function focusedCommentRootId(postId: number) {
    return focusedThread?.postId === postId ? focusedThread.rootId : undefined;
  }

  function openFeedCommentDetail(post: Post, comment: FeedComment) {
    navigate(feedCommentPath(post.id, comment.id, comment.author));
  }

  function closeFeedCommentDetail(post: Post, commentId: number) {
    setFocusedThread(null);
    const parentId = post.comments.find(comment => comment.id === commentId)?.parentId;
    const parent = post.comments.find(comment => comment.id === parentId);
    if (parent) openFeedCommentDetail(post, parent);
    else navigate(feedPostPath(post.id, post.author));
  }

  return { closeFeedCommentDetail, closeFeedPostDetails, focusedCommentRootId, openFeedCommentDetail, openFeedCommentThread, openFeedPostDetails };
}