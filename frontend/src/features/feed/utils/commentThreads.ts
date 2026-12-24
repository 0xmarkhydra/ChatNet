import type { FeedComment } from '../commentTypes'
import type { CommentSortOrder } from '../types'

export type CommentThreads = {
  /** Root comment id for every comment id. */
  rootByID: Map<number, number>
  /** Root id -> the root and all of its replies, oldest first. */
  threads: Map<number, FeedComment[]>
  /** Parent id -> number of direct replies. */
  directReplies: Map<number, number>
}

// One visual indent keeps deep replies readable; parentId preserves the full tree.
export function groupCommentThreads(comments: FeedComment[]): CommentThreads {
  const rootByID = new Map<number, number>()
  const threads = new Map<number, FeedComment[]>()
  const directReplies = new Map<number, number>()
  for (const comment of [...comments].sort((a, b) => a.id - b.id)) {
    const root = (comment.parentId && rootByID.get(comment.parentId)) || comment.id
    rootByID.set(comment.id, root)
    if (!threads.has(root)) threads.set(root, [])
    threads.get(root)!.push(comment)
    if (comment.parentId != null && !Number.isNaN(comment.parentId)) {
      directReplies.set(comment.parentId, (directReplies.get(comment.parentId) ?? 0) + 1)
    }
  }
  return { rootByID, threads, directReplies }
}

export function orderCommentThreads(threads: Map<number, FeedComment[]>, sortOrder: CommentSortOrder) {
  return [...threads].sort(([a, aComments], [b, bComments]) => {
    if (sortOrder === 'engagement') {
      const score = (entries: FeedComment[]) => (entries[0]?.likes ?? 0) + (entries[0]?.threadReplyCount ?? entries.length - 1)
      const difference = score(bComments) - score(aComments)
      if (difference) return difference
    }
    const dateDiff = Date.parse(aComments[0]?.createdAt || '') - Date.parse(bComments[0]?.createdAt || '')
    return (sortOrder === 'oldest' ? 1 : -1) * (Number.isFinite(dateDiff) && dateDiff !== 0 ? dateDiff : a - b)
  })
}
