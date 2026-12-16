import { describe, expect, it } from 'vitest'
import type { Post } from '../../features/feed/types'
import { selectDisplayedFeedPosts } from './feedListSelector'

const post = (id: number, score?: number): Post => ({
  id, author: 'tester', content: '', likes: 0, liked: false, comments: [],
  createdAt: new Date(id * 1000).toISOString(), recommendationScore: score,
})
describe('topic personalized feed', () => {
  const args = {searchActive: false, searchPosts: [], savedPosts: [], followingPosts: [], likePreviews: {}}
  it('ranks only the loaded for-you candidates without mutating the chronological source', () => {
    const source = [post(3, 10), post(2, 40), post(1, 40)]
    expect(selectDisplayedFeedPosts({...args, visiblePosts: source, filter: 'all'}).map(p=>p.id)).toEqual([2,1,3])
    expect(source.map(p=>p.id)).toEqual([3,2,1])
    expect(selectDisplayedFeedPosts({...args, visiblePosts: source, filter: 'latest'}).map(p=>p.id)).toEqual([3,2,1])
  })
  it('keeps the legacy ordering when scores are absent', () => {
    const source = [post(1), post(3)]
    expect(selectDisplayedFeedPosts({...args, visiblePosts: source, filter:'all'})).toBe(source)
  })
  it('keeps older pages below the current page even with higher scores', () => {
    const source = [4,3,2,1].map((id,i) => ({...post(id,100-id),recommendationOrder:[3,4,2,1][i]}))
    expect(selectDisplayedFeedPosts({...args, visiblePosts:source,filter:'all'}).map(p=>p.id)).toEqual([3,4,2,1])
    expect(selectDisplayedFeedPosts({...args, visiblePosts:source,filter:'latest'}).map(p=>p.id)).toEqual([4,3,2,1])
  })
})
