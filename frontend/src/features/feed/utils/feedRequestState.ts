import type { Post } from '../types'

export function appendUniquePosts(current: Post[], incoming: Post[]): Post[] {
  const ids = new Set(current.map(post => post.id))
  return [...current, ...incoming.filter(post => {
    if (ids.has(post.id)) return false
    ids.add(post.id)
    return true
  })]
}

/** Raw cursor for legacy descending-ID pages (not ranked or locally sorted lists). */
export function nextLegacyPostBefore(posts: readonly Pick<Post, 'id'>[], previous: number | null = null): number | null {
  const next = posts.at(-1)?.id
  return typeof next === 'number' && Number.isSafeInteger(next) && next > 0 &&
    (previous === null || next < previous) ? next : null
}

type FeedRequestState = {
  sessionId: string | undefined
  revision: number
  sequence: number
}

export function isCurrentFeedRefresh(request: FeedRequestState, current: FeedRequestState): boolean {
  return request.sessionId === current.sessionId &&
    request.revision === current.revision &&
    request.sequence === current.sequence
}

/** A quick repost occupies the same feed slot as its original. Quotes are distinct posts. */
export function collapseQuickReposts(items: Post[]): Post[] {
  const seen = new Set<number>()
  return items.filter(item => {
    const key = item.repostKind === 'quick' ? item.originalPost?.id ?? item.id : item.id
    if (seen.has(key)) return false
    seen.add(key)
    return true
  })
}
/** Refresh known items in place; defer newly arrived items while the reader is away from the top. */
export function mergeRefreshedPosts(current: Post[], incoming: Post[], preserveOrder: boolean): Post[] {
  if (!preserveOrder || current.length === 0) return appendUniquePosts(incoming, current)
  const updates = new Map(incoming.map(post => [post.id, post]))
  return current.map(post => updates.get(post.id) ?? post)
}

/** The backend owns both the order and the opaque pagination cursor. */
export function parseRankedFeedPage(value: unknown): { posts: Post[]; nextCursor?: string } {
  if (!value || typeof value !== 'object' || !('posts' in value) || !Array.isArray(value.posts)) {
    throw new Error('Invalid ranked feed page')
  }
  const nextCursor = 'nextCursor' in value ? value.nextCursor : undefined
  if (nextCursor !== undefined && (typeof nextCursor !== 'string' || !nextCursor)) {
    throw new Error('Invalid ranked feed cursor')
  }
  return { posts: value.posts as Post[], nextCursor }
}
