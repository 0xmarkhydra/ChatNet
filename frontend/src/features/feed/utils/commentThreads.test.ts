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

  it('breaks equal timestamps by ID, including equivalent time zones', () => {
    const sameTime = new Map([
      [9, [c(9, null, { createdAt: '2026-12-20T07:00:00+07:00' })]],
      [2, [c(2, null, { createdAt: '2026-12-20T00:00:00Z' })]],
    ])
    expect(orderCommentThreads(sameTime, 'oldest').map(([id]) => id)).toEqual([2, 9])
    expect(orderCommentThreads(sameTime, 'newest').map(([id]) => id)).toEqual([9, 2])
    expect(orderCommentThreads(sameTime, 'engagement').map(([id]) => id)).toEqual([9, 2])
  })

  it('uses ID fallback when one timestamp is invalid', () => {
    const invalidTime = new Map([
      [8, [c(8, null, { createdAt: 'invalid' })]],
      [3, [c(3, null, { createdAt: '2026-12-19T00:00:00Z' })]],
    ])
    expect(orderCommentThreads(invalidTime, 'oldest').map(([id]) => id)).toEqual([3, 8])
    expect(orderCommentThreads(invalidTime, 'newest').map(([id]) => id)).toEqual([8, 3])
    expect(orderCommentThreads(invalidTime, 'engagement').map(([id]) => id)).toEqual([8, 3])
  })

  it('uses the authoritative reply count, including zero, before falling back to loaded replies', () => {
    const ranked = new Map([
      [1, [c(1, null, { likes: 0, threadReplyCount: 4 })]],
      [2, [c(2, null, { likes: 1, threadReplyCount: 0 }), c(4, 2), c(5, 2)]],
      [3, [c(3, null, { likes: 0 }), c(6, 3), c(7, 3)]],
    ])
    expect(orderCommentThreads(ranked, 'engagement').map(([id]) => id)).toEqual([1, 3, 2])
  })

  it('preserves normalized thread identities and input ordering across sort modes', () => {
    const rows = [c(3, 1), c(1, null), c(2, null)]
    const originalIds = rows.map(({ id }) => id)
    const grouped = groupCommentThreads(rows).threads
    const originalEntries = [...grouped]
    for (const mode of ['newest', 'oldest', 'engagement'] as const) {
      const ordered = orderCommentThreads(grouped, mode)
      expect(ordered).toHaveLength(grouped.size)
      for (const [id, entries] of ordered) expect(entries).toBe(grouped.get(id))
      expect([...grouped]).toEqual(originalEntries)
      expect(grouped.get(1)?.map(({ id }) => id)).toEqual([1, 3])
    }
    expect(rows.map(({ id }) => id)).toEqual(originalIds)
  })

  it('handles empty and single-root snapshots without mutating them', () => {
    const empty = new Map<number, FeedComment[]>()
    const single = new Map([[1, [c(1, null)]]])
    for (const mode of ['newest', 'oldest', 'engagement'] as const) {
      expect(orderCommentThreads(empty, mode)).toEqual([])
      expect(orderCommentThreads(single, mode)).toEqual([...single])
    }
  })
})
