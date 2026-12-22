import { describe, expect, it } from 'vitest'
import type { Post } from '../../features/feed/types'
import { selectDisplayedFeedPosts } from './feedListSelector'

const post = (id: number, score?: number): Post => ({
  id, author: 'tester', content: '', likes: 0, liked: false, comments: [],
  createdAt: new Date(id * 1000).toISOString(), recommendationScore: score,
})
describe('server-ranked personalized feed', () => {
  const args = {searchActive: false, searchPosts: [], savedPosts: [], followingPosts: [], likePreviews: {}}
  it('renders backend response order without computing a score or reordering slots', () => {
    const source = [
      {...post(2, 10), recommendationOrder: 1},
      {...post(1, 40), recommendationOrder: 3},
      {...post(3, 99), recommendationOrder: 2},
    ]
    expect(selectDisplayedFeedPosts({...args, visiblePosts: source, filter: 'all'})).toBe(source)
    expect(source.map(p=>p.id)).toEqual([2,1,3])
    expect(selectDisplayedFeedPosts({...args, visiblePosts: source, filter: 'latest'}).map(p=>p.id)).toEqual([3,2,1])
  })
  it('keeps the next server page below the first page regardless of score', () => {
    const source = [post(4, 1), post(3, 2), post(2, 99), post(1, 100)]
    expect(selectDisplayedFeedPosts({...args, visiblePosts: source, filter: 'all'})).toBe(source)
  })
})
