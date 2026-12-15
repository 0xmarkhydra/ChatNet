import type { Dispatch, SetStateAction } from "react";
import { feedCommentPath, feedPostPath, feedPostIdFromPath } from "../../../shared/utils/feedPostPath";
import { useLocation, useNavigate } from "react-router-dom";
import type { Post } from "../types";
import type { FeedComment } from "../components/FeedDiscussion";
import { useScopedState } from "../../../shared/hooks/useScopedState";
import { postDetailClosePlan, postDetailOpenContext } from "../utils/postDetailNavigation";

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
    const { search, state } = postDetailOpenContext(location);
    navigate({ pathname: feedPostPath(id, username ?? resolveAuthor?.(id)), search }, { state });
  }

  function closeDetails(mode: 'back' | 'replace') {
    setFocusedThread(null);
    setActivePostId(null);
    const plan = postDetailClosePlan(location, mode);
    if (!plan) return;
    if (plan.goBack) navigate(-1);
    else navigate(plan.returnTo, { replace: true });
    return plan.returnTo;
  }

  function openFeedCommentThread(postId: number, rootId?: number) {
    setFocusedThread(rootId === undefined ? null : { postId, rootId });
    openFeedPostDetails(postId);
  }

  function focusedCommentRootId(postId: number) {
    return focusedThread?.postId === postId ? focusedThread.rootId : undefined;
  }

  function openFeedCommentDetail(post: Post, comment: FeedComment) {
    navigate({ pathname: feedCommentPath(post.id, comment.id, comment.author), search: location.search }, { state: { commentPushed: feedPostIdFromPath(location.pathname) === post.id } });
  }

  function closeFeedCommentDetail(post: Post, commentId: number) {
    setFocusedThread(null);
    const parentId = post.comments.find(comment => comment.id === commentId)?.parentId;
    const parent = post.comments.find(comment => comment.id === parentId);
    if (location.state?.commentPushed === true) navigate(-1);
    else navigate({ pathname: parent ? feedCommentPath(post.id, parent.id, parent.author) : feedPostPath(post.id, post.author), search: location.search }, { replace: true });
  }

  return { closeFeedCommentDetail, closeFeedPostDetails: () => closeDetails('back'), replaceFeedPostDetails: () => closeDetails('replace'), focusedCommentRootId, openFeedCommentDetail, openFeedCommentThread, openFeedPostDetails };
}