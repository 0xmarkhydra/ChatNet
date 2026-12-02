import type { Post } from '../types'
import FeedReactionControl from './FeedReactionControl'

export default function FeedLikeButton({ post, busy, onLike, count }: {
  post: Pick<Post, 'liked' | 'myReaction'>
  busy: boolean
  count?: number
  onLike: (emoji: string) => void
}) {
  return <FeedReactionControl post={post} busy={busy} count={count} react={(_, emoji) => onLike(emoji)} />
}
