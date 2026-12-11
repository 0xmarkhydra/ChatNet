import type { FeedComment } from '../types'

// The confirmed snapshot is never mutated. Dropping a preview therefore rolls
// back against the latest server data rather than restoring an obsolete copy.
export function applyCommentPreview(
  confirmed: FeedComment[],
  edit: { id: number; content: string } | null,
  deleted: number | null,
): FeedComment[] {
  let visible = confirmed
  if (deleted !== null) {
    const hidden = new Set([deleted])
    const children = new Map<number, number[]>()
    for (const comment of confirmed) {
      if (comment.parentId == null) continue
      const ids = children.get(comment.parentId) ?? []
      ids.push(comment.id)
      children.set(comment.parentId, ids)
    }
    const queue = [deleted]
    for (let i = 0; i < queue.length; i++) {
      for (const id of children.get(queue[i]) ?? []) {
        if (!hidden.has(id)) { hidden.add(id); queue.push(id) }
      }
    }
    visible = confirmed.filter(comment => !hidden.has(comment.id))
  }
  return edit ? visible.map(comment => comment.id === edit.id ? { ...comment, content: edit.content } : comment) : visible
}
