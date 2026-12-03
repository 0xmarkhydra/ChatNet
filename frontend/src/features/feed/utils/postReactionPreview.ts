import type { Post } from '../types'

/** The user's reaction is singular; switching emoji does not add a new like. */
export function nextPostReactionPreview(
  post: Pick<Post, 'liked' | 'myReaction'>,
  emoji: string,
): boolean {
  const current = post.myReaction || (post.liked ? '👍' : '')
  return current === emoji ? false : true
}
