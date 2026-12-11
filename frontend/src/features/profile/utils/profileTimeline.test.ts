import { describe, expect, it } from 'vitest'
import type { Post } from '../../feed'
import { appendVisitorPage, changedFeedPosts, reconcileVisitorPosts, visitorPageCursor } from './profileTimeline'

function post(id: number, visibility: Post['visibility'] = 'public', extra: Partial<Post> = {}): Post {
  return { id, author: 'aki', content: String(id), likes: 0, liked: false, comments: [], createdAt: '2026-01-01', visibility, ...extra }
}

describe('visitor timeline reconciliation', () => {
  it('keeps the cursor independent of display permissions and rejects non-progressing pages', () => {
    const page = [post(20), post(19), post(18, 'private'), post(17, 'friends')]
    expect(appendVisitorPage([], page, false, 'me').map(p => p.id)).toEqual([20, 19])
    expect(visitorPageCursor(page)).toBe(17)
    expect(visitorPageCursor(page, 17)).toBeUndefined()
    expect(visitorPageCursor([post(20), post(15), post(16)], 17)).toBe(15)
  })

  it('preserves current copies and discards duplicate, private and unauthorized incoming posts', () => {
    const current = post(20, 'public', { likes: 4 })
    const incoming = post(19)
    expect(appendVisitorPage([current], [post(20), incoming, incoming, post(18, 'friends'), post(17, 'private'), post(16, 'private', { author: 'me' })], false, 'me')).toEqual([current, incoming, post(16, 'private', { author: 'me' })])
  })

  it('does not replace a more recent local copy on unrelated feed updates', () => {
    const old = post(20)
    const current = [post(20, 'public', { likes: 5 })]
    const changes = changedFeedPosts([old], [old, post(99)])
    expect(reconcileVisitorPosts(current, changes, false, 'me')).toBe(current)
  })

  it('removes revoked posts without inserting newly arrived Feed-only records', () => {
    const first = post(20)
    const second = post(19)
    const third = post(18)
    const updated = post(18, 'public', { likes: 3 })
    const changes = changedFeedPosts([first, second, third], [post(20, 'private'), post(19, 'friends'), updated, post(100)])
    expect(reconcileVisitorPosts([first, second, third], changes, false, 'me')).toEqual([updated])
    expect(reconcileVisitorPosts([first, second, third], changes, true, 'me')).toEqual([post(19, 'friends'), updated])
  })
})
