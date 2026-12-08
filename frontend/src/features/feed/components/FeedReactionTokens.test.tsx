import { describe, expect, it, vi } from 'vitest'
import { renderToStaticMarkup } from 'react-dom/server'
import { readFileSync } from 'node:fs'
const styles = readFileSync(new URL('../styles/feed-actions.css', import.meta.url), 'utf8')
import FeedLikeButton from './FeedLikeButton'

vi.mock('../utils/postHeartBurst', () => ({ burstPostHearts: vi.fn() }))

describe('Feed reaction semantic tokens', () => {
  it('keeps pressed state and liked visual color independent of primary', () => {
    const markup = renderToStaticMarkup(<FeedLikeButton post={{ liked: true, myReaction: '❤️' }} busy={false} onLike={() => {}} />)
    expect(markup).toContain('aria-pressed="true"')
    expect(markup).toContain('data-reaction-tone="heart"')
    expect(styles).toMatch(/button\.feed-like-button\[data-reaction-tone="heart"\]\s*\{\s*color:\s*var\(--soco-reaction-like\)/)
    expect(styles).toMatch(/button\.feed-like-button\[data-reaction-tone="heart"\]:hover\s*\{\s*background-color:\s*var\(--soco-reaction-like-hover\)/)
    expect(markup).toContain('Yêu thích')
  })

  it('does not mark an unliked post as pressed', () => {
    const markup = renderToStaticMarkup(<FeedLikeButton post={{ liked: false, myReaction: undefined }} busy={true} onLike={() => {}} />)
    expect(markup).toContain('aria-pressed="false"')
    expect(markup).toContain('disabled')
    expect(markup).not.toContain('data-reaction-tone=')
  })
})