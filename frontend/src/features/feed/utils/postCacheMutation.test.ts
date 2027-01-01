import { describe, expect, it, vi } from 'vitest'
import type { Post } from '../types'
import { patchPostCaches, patchPostComments, patchPostList } from './postCacheMutation'

const post: Post = { id: 1, author: 'alice', content: 'new text', likes: 3, liked: true, comments: [], createdAt: '' }

describe('post cache mutation', () => {
  it('retains the same list when nothing changes and never invokes an absent patch', () => {
    const list = [post, { ...post, id: 2 }]
    const update = vi.fn((p: Post) => p)
    expect(patchPostList(list, 999, update)).toBe(list)
    expect(update).not.toHaveBeenCalled()
    expect(patchPostList(list, 1, update)).toBe(list)
    expect(update).toHaveBeenCalledExactlyOnceWith(post)
  })

  it('copies once on change, patches duplicate IDs in order and preserves other references', () => {
    const duplicate = { ...post, likes: 20 }
    const other = { ...post, id: 2 }
    const list = [post, other, duplicate]
    const patch = vi.fn((p: Post) => ({ ...p, likes: p.likes + 1 }))
    const next = patchPostList(list, 1, patch)
    expect(next).not.toBe(list)
    expect(next).toEqual([{ ...post, likes: 4 }, other, { ...duplicate, likes: 21 }])
    expect(next[1]).toBe(other)
    expect(patch.mock.calls).toEqual([[post], [duplicate]])
    expect(list).toEqual([post, other, duplicate])
  })

  it('preserves newer non-comment fields and authoritative total count', () => {
    const result = patchPostComments(post, { ...post, content: 'old text', likes: 0, liked: false, commentCount: 50 })
    expect(result).toEqual({ ...post, commentCount: 50 })
  })

  it('patches every cache independently without replacing newer fields or unrelated posts', () => {
    const other = { ...post, id: 2 }
    const lists = Array.from({ length: 6 }, (_, i) => [{ ...post, likes: i }, other])
    const setter = (i: number) => (update: (posts: Post[]) => Post[]) => { lists[i] = update(lists[i]) }
    const patcher = (i: number) => (id: number, update: (post: Post) => Post) => setter(i)(posts => posts.map(p => p.id === id ? update(p) : p))
    patchPostCaches({
      setPosts: setter(0), setSavedPosts: setter(1), setProfilePosts: setter(2),
      followingFeed: { patchPost: patcher(3) }, postSearch: { patchPost: patcher(4) }, patchRoutedPost: patcher(5),
    } as Parameters<typeof patchPostCaches>[0], 1, current => patchPostComments(current, { ...post, commentCount: 10 }))
    lists.forEach((list, i) => {
      expect(list[0]).toMatchObject({ likes: i, commentCount: 10 })
      expect(list[1]).toBe(other)
    })
  })
})
