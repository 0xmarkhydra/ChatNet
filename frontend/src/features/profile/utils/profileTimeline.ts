import type { Post } from '../../feed'

// A timeline cursor belongs to the server page, not the filtered UI list.
export function visitorPageCursor(items: Post[], before?: number): number | undefined {
  const ids = items.map(post => post.id).filter(id => Number.isSafeInteger(id) && id > 0 && (before === undefined || id < before))
  return ids.length ? Math.min(...ids) : undefined
}

export function canDisplayVisitorPost(post: Post, accepted: boolean, currentUser: string): boolean {
  if (post.author === currentUser) return true
  return post.visibility !== 'private' && (accepted || post.visibility !== 'friends')
}

// Keep already loaded copies (which may have received newer updates) and
// accept each server page item only once. Do not insert Feed-only posts.
export function appendVisitorPage(current: Post[], items: Post[], accepted: boolean, currentUser: string): Post[] {
  const seen = new Set(current.map(post => post.id))
  const result = [...current]
  for (const post of items) {
    if (!Number.isSafeInteger(post.id) || post.id <= 0 || seen.has(post.id)) continue
    seen.add(post.id)
    if (canDisplayVisitorPost(post, accepted, currentUser)) result.push(post)
  }
  return result
}

// Only a changed cache record is an update. An unrelated Feed change must
// not overwrite a newer Profile copy with an unchanged, older Feed snapshot.
export function changedFeedPosts(previous: Post[], next: Post[]): Map<number, Post> {
  const old = new Map(previous.map(post => [post.id, post]))
  return new Map(next.filter(post => old.get(post.id) !== post).map(post => [post.id, post]))
}

export function reconcileVisitorPosts(current: Post[], changes: Map<number, Post>, accepted: boolean, currentUser: string): Post[] {
  let changed = false
  const result: Post[] = []
  for (const post of current) {
    const next = changes.get(post.id) ?? post
    if (!canDisplayVisitorPost(next, accepted, currentUser)) { changed = true; continue }
    changed ||= next !== post
    result.push(next)
  }
  return changed ? result : current
}
