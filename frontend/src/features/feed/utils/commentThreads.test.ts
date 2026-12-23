import { describe, expect, it } from 'vitest'
import type { FeedComment } from '../commentTypes'
import { groupCommentThreads, orderCommentThreads } from './commentThreads'

const c = (id: number, parentId: number | null, extra: Partial<FeedComment> = {}) =>
  ({ id, parentId, author: 'a', content: String(id), createdAt: `2026-12-${String(10 + id).padStart(2, '0')}T00:00:00Z`, ...extra }) as FeedComment

describe('groupCommentThreads', () => {
  it('flattens deep replies under their root and counts direct replies', () => {
    const { rootByID, threads, directReplies } = groupCommentThreads([c(3, 2), c(1, null), c(2, 1), c(4, 1), c(5, null)])
    expect(rootByID.get(3)).toBe(1)
    expect(threads.get(1)!.map((x) => x.id)).toEqual([1, 2, 3, 4])
    expect(threads.get(5)!.map((x) => x.id)).toEqual([5])
    expect(directReplies.get(1)).toBe(2)
    expect(directReplies.get(2)).toBe(1)
    expect(directReplies.get(5)).toBeUndefined()
  })
})

describe('orderCommentThreads', () => {
  const threads = groupCommentThreads([c(1, null, { likes: 0 }), c(2, null, { likes: 5 }), c(3, 1)]).threads
  it('orders oldest and newest by root creation time', () => {
    expect(orderCommentThreads(threads, 'oldest').map(([id]) => id)).toEqual([1, 2])
    expect(orderCommentThreads(threads, 'newest').map(([id]) => id)).toEqual([2, 1])
  })
  it('orders engagement by likes plus replies', () => {
    expect(orderCommentThreads(threads, 'engagement').map(([id]) => id)).toEqual([2, 1])
  })
})
