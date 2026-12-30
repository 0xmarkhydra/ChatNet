import type { Dispatch, SetStateAction } from 'react'
import type { NavigateFunction } from 'react-router-dom'
import type { ApiRequest, Notice } from '../../../shared/types/api'
import type { Tab } from '../../../shared/types/navigation'
import type { Post } from '../types'
import type { PostMentionNotification } from '../utils/postMentionNotifications'

type Options = {
  isCurrentMentionVisit: () => boolean
  apiFetch: ApiRequest
  setPosts: Dispatch<SetStateAction<Post[]>>
  setFeedCommunitiesOpen: (value: boolean) => void
  setTab: (value: Tab) => void
  navigate: NavigateFunction
  feedPostPath: (postId: number, username?: string) => string
  readPostMention: (id: number) => Promise<void>
  setNotice: Notice
}

/** The marketplace lists only orders the viewer bought; a seller has no page for the order. */
async function isOwnPurchase(apiFetch: ApiRequest, orderId: number) {
  try {
    const response = await apiFetch(`/api/marketplace/orders?before=${orderId + 1}&limit=1`, { cache: 'no-store' })
    if (!response.ok) return true
    const { orders } = await response.json() as { orders: { id: number }[] }
    return orders.some(order => order.id === orderId)
  } catch {
    return true // The orders page reports its own load error and offers a retry.
  }
}

/** Loads mention targets before navigation, discarding stale responses on account switch. */
export function createOpenMentionPost({
  isCurrentMentionVisit, apiFetch, setPosts, setFeedCommunitiesOpen,
  setTab, navigate, feedPostPath, readPostMention, setNotice,
}: Options) {
  async function openMentionPost(mention: PostMentionNotification) {
    if (!isCurrentMentionVisit()) return;
    if (mention.kind?.startsWith('travel_')) {
      setTab('travel');
      navigate('/travel?tab=trips');
      void readPostMention(mention.id);
      return;
    }
    if (mention.kind === 'order_status') {
      const purchase = await isOwnPurchase(apiFetch, mention.orderId ?? 0);
      if (!isCurrentMentionVisit()) return;
      if (purchase) navigate('/marketplace?view=orders');
      void readPostMention(mention.id);
      return;
    }
    try {
      const response = await apiFetch(`/api/posts/${mention.postId}?comments=preview`, { cache: "no-store" });
      if (!response.ok) throw new Error(response.status === 404
        ? "Bài viết không tồn tại hoặc bạn không còn quyền xem."
        : "Không mở được bài viết.");
      const post = await response.json() as Post;
      if (!isCurrentMentionVisit()) return;
      setPosts(current => [post, ...current.filter(item => item.id !== post.id)]);
      setFeedCommunitiesOpen(false);
      setTab("feed");
      navigate(feedPostPath(post.id, post.author), { state: { postId: post.id } });
      void readPostMention(mention.id);
    } catch (error) {
      if (isCurrentMentionVisit())
        setNotice(error instanceof Error ? error.message : "Không mở được bài viết.", "error");
    }
  }

  return openMentionPost
}