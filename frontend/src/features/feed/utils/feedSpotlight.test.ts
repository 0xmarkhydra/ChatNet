import { describe, expect, it } from 'vitest'
import type { Post } from '../types'
import { feedSpotlight, headline, spotlightExcerpt } from './feedSpotlight'

const now = Date.parse('2026-12-29T08:00:00Z')
const photo = (id: number) => [{ storageRef: 's' + id, name: 'p.jpg', sizeBytes: 1, contentType: 'image/jpeg', kind: 'image' as const, url: `/p${id}.jpg` }]
const post = (id: number, over: Partial<Post> = {}): Post => ({
  id, author: 'u' + id, content: 'Bài viết số ' + id + ' về chuyến đi Hội An.', likes: 0, liked: false, comments: [],
  createdAt: new Date(now - id * 3_600_000).toISOString(), ...over,
})

describe('headline', () => {
  it('keeps the first sentence', () => {
    expect(headline('Hoàng hôn ở Hội An đẹp quá! Ai đi phố cổ tối nay?')).toBe('Hoàng hôn ở Hội An đẹp quá!')
  })
  it('shortens a long sentence on a word', () => {
    const text = 'Một ' + 'chuyến đi rất dài '.repeat(10)
    const result = headline(text, 40)
    expect(result.endsWith('…')).toBe(true)
    expect(Array.from(result).length).toBeLessThanOrEqual(41)
  })
})

describe('spotlightExcerpt', () => {
  const p = (content: string) => post(1, { content })
  it('drops the sentence used as the headline', () => {
    const content = 'Hoàng hôn ở Hội An đẹp quá! Ai đi phố cổ tối nay?'
    expect(spotlightExcerpt({ post: p(content), headline: headline(content) })).toBe('Ai đi phố cổ tối nay?')
  })
  it('is empty for a one-sentence post and keeps the whole text under a shortened headline', () => {
    expect(spotlightExcerpt({ post: p('Chỉ một câu thôi.'), headline: 'Chỉ một câu thôi.' })).toBe('')
    const long = 'Một ' + 'chuyến đi rất dài '.repeat(10)
    expect(spotlightExcerpt({ post: p(long), headline: headline(long, 40) })).toBe(long.trim())
  })
})

describe('feedSpotlight', () => {
  it('puts the strongest post with a photo on the cover and picks three more reads', () => {
    const posts = [post(1), post(2, { attachments: photo(2), likes: 40 }), post(3, { attachments: photo(3) }), post(4), post(5)]
    const spotlight = feedSpotlight(posts, now)
    expect(spotlight?.cover.post.id).toBe(2)
    expect(spotlight?.cover.image).toBe('/p2.jpg')
    expect(spotlight?.reads.map(read => read.post.id)).toEqual([3, 1, 4])
  })

  it('skips quick reposts, private posts and one-word posts', () => {
    const posts = [post(1, { attachments: photo(1), repostKind: 'quick' }), post(2, { attachments: photo(2), visibility: 'private' }), post(3, { content: 'ok' }), post(4)]
    expect(feedSpotlight(posts, now)).toBeNull()
  })

  it('needs a photo for the cover and at least two other reads', () => {
    expect(feedSpotlight([post(1), post(2), post(3)], now)).toBeNull()
    expect(feedSpotlight([post(1, { attachments: photo(1) }), post(2)], now)).toBeNull()
  })

  it('uses the place, then the community, then the topic as the kicker', () => {
    const posts = [post(1, { attachments: photo(1), place: { id: 'p', name: 'Hội An' } }), post(2, { communityName: 'Phượt' }), post(3, { topic: 'Ẩm thực' })]
    const spotlight = feedSpotlight(posts, now)
    expect(spotlight?.cover.kicker).toBe('Hội An')
    expect(spotlight?.reads.map(read => read.kicker)).toEqual(['Phượt', 'Ẩm thực'])
  })
})
