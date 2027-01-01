import { describe, expect, it } from 'vitest'
import type { Post } from '../types'
import { appendUniquePosts } from './feedRequestState'

const post = (id: number, content = '') => ({ id, content } as Post)

describe('appendUniquePosts', () => {
  it('keeps existing posts and the first occurrence of each new ID in server order', () => {
    const existing = post(9, 'current')
    const first = post(7, 'first')
    const last = post(8)
    const current = [existing]
    const incoming = [post(9, 'stale'), first, post(7, 'duplicate'), last, post(9)]
    const result = appendUniquePosts(current, incoming)
    expect(result).toEqual([existing, first, last])
    expect(result[0]).toBe(existing)
    expect(result[1]).toBe(first)
    expect(current).toEqual([existing])
    expect(incoming).toHaveLength(5)
  })

  it('deduplicates an incoming page even with an empty current list', () => {
    const first = post(3)
    expect(appendUniquePosts([], [first, post(3, 'later'), post(2)])).toEqual([first, post(2)])
    expect(appendUniquePosts([first], [post(3), post(3)])).toEqual([first])
    expect(appendUniquePosts([first], [])).toEqual([first])
  })

  it('keeps distinct repost IDs separate from their original', () => {
    const original = post(4)
    const quick = { ...post(5), repostKind: 'quick', originalPost: original } as Post
    const quote = { ...post(6), repostKind: 'quote', originalPost: original } as Post
    expect(appendUniquePosts([original], [quick, quote, quick])).toEqual([original, quick, quote])
  })
})
