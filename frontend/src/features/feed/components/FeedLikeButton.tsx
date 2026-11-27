import { Heart } from 'lucide-react'
import type { Post } from '../types'
import { burstPostHearts } from '../utils/postHeartBurst'
import '../styles/feed-actions.css'
import { postActionClassName } from './postCardStyles'
import FeedReactionControl from './FeedReactionControl'

// Compact feed cards share the existing full reaction picker. Post details retain their heart affordance.
export default function FeedLikeButton({
  post, busy, onLike, count,
}: {
  post: Pick<Post, 'liked' | 'myReaction'>
  busy: boolean
  count?: number
  onLike: (emoji: string) => void
}) {
  if (count !== undefined) return <FeedReactionControl post={post} busy={busy} count={count} react={(_, emoji) => onLike(emoji)} />
  const selectedReaction = post.myReaction || (post.liked ? '👍' : '')
  const liked = Boolean(selectedReaction)
  return (
    <button
      type="button"
      className={`feed-post-like feed-like-button ${postActionClassName}${liked ? ' is-liked text-reaction-like! hover:bg-reaction-like-hover!' : ''}`}
      disabled={busy}
      aria-pressed={liked}
      aria-busy={busy}
      aria-label={liked ? 'Bỏ thích bài viết' : 'Thích bài viết'}
      onClick={(event) => {
        if (!liked) burstPostHearts(event.currentTarget)
        onLike(selectedReaction || '❤️')
      }}
    >
      <Heart size={18} fill={liked ? 'currentColor' : 'none'} aria-hidden="true" />
      <span>{liked ? 'Đã thích' : 'Thích'}</span>
    </button>
  )
}
