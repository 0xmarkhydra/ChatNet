// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { MemoryRouter } from 'react-router-dom'
import { expect, it, vi } from 'vitest'
import type { Post } from '../types'
import PostCommentsPage from './PostCommentsPage'

it('shows the trip and experience blocks of the post', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.stubGlobal('ResizeObserver', class { observe() {} disconnect() {} })
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const post: Post = { id: 1, author: 'alice', content: '🧳 Phú Quốc | Phú Quốc | 2026-12-19 | 2026-12-21\n⭐ 4\n💡 Đi sớm\nHello', createdAt: '2026-12-22T00:00:00Z', likes: 0 } as Post
  const noop = () => {}
  try {
    await act(async () => root.render(
      <MemoryRouter>
        <PostCommentsPage pageMode post={post} onClose={noop} username="alice" token="t" targetLanguage="" likeBusy={false}
          request={async () => Response.json([])} onLike={async () => {}} onReactionUsers={noop} onUpdated={noop}
          onDeleted={noop} onFeedback={noop} onAuthorOpen={noop} sortOrder="newest" onSortChange={noop}>{null}</PostCommentsPage>
      </MemoryRouter>,
    ))
    expect(host.querySelector('[data-slot="post-trip"]')?.textContent).toContain('Phú Quốc')
    expect(host.querySelector('[data-slot="post-experience"]')?.textContent).toContain('Đi sớm')
  } finally {
    act(() => root.unmount())
    host.remove()
    vi.unstubAllGlobals()
  }
})
