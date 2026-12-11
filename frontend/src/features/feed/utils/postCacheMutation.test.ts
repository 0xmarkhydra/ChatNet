import { describe, expect, it } from 'vitest'
import type { Post } from '../types'
import { patchPostCaches, patchPostComments } from './postCacheMutation'

const post: Post = { id: 1, author: 'alice', content: 'new text', likes: 3, liked: true, comments: [], createdAt: '' }

describe('post cache mutation', () => {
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
