// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import { UiLocaleContext } from '@/shared/i18n/locale'
import type { Post } from '../types'
import { PostCardHeader } from './PostCardSections'

it('shows LIVE for recent public posts in both layouts, expires without a refresh and respects the audience', () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.useFakeTimers()
  vi.setSystemTime(new Date('2026-12-04T09:00:00Z'))
  const host = document.createElement('div')
  const root = createRoot(host)
  const post = {
    id: 1, author: 'alice', content: 'Hello', visibility: 'public',
    createdAt: '2026-12-04T08:59:00Z', cameraCapturedAt: '2026-12-04T08:58:45Z', photoSource: 'camera',
    attachments: [{ kind: 'image', storageRef: 'feed/1/photo.jpg', name: 'photo.jpg', contentType: 'image/jpeg', sizeBytes: 100 }], likes: 0, liked: false, comments: [],
  } as Post
  const noop = vi.fn()
  const render = (value: Post, layout: 'classic' | 'thread' = 'classic', locale: 'vi' | 'en' | 'zh' | 'ja' | 'ko' = 'vi') =>
    act(() => root.render(<UiLocaleContext.Provider value={{ locale }}>
      <PostCardHeader layout={layout} post={value} authorLabel="Alice" name="bob" openPost={noop}
        apiFetch={vi.fn()} syncFeedPost={noop} removeFeedPost={noop} setNotice={noop} />
    </UiLocaleContext.Provider>))
  const badge = () => host.querySelector('[data-slot="public-post-live"]')
  try {
    for (const layout of ['classic', 'thread'] as const) {
      for (const [locale, label] of [
        ['vi', 'Vừa đăng'], ['en', 'Just posted'], ['zh', '刚发布'],
        ['ja', '投稿したばかり'], ['ko', '방금 게시됨'],
      ] as const) {
        render(post, layout, locale)
        expect(badge()?.textContent).toBe('LIVE')
        expect(badge()?.getAttribute('title')).toBe(label)
      }
    }
    act(() => vi.advanceTimersByTime(239_999))
    expect(badge()).not.toBeNull()
    act(() => vi.advanceTimersByTime(1))
    expect(badge()).toBeNull()

    const recent = { ...post, createdAt: new Date().toISOString(), cameraCapturedAt: new Date().toISOString() }
    render(recent)
    expect(badge()).not.toBeNull()
    for (const visibility of ['friends', 'private', undefined] as const) {
      render({ ...recent, visibility })
      expect(badge()).toBeNull()
    }
    render({ ...recent, photoSource: 'library' })
    expect(badge()).toBeNull()
    render({ ...recent, photoSource: undefined })
    expect(badge()).toBeNull()
    render({ ...recent, cameraCapturedAt: '2026-12-04T08:00:00Z' })
    expect(badge()).toBeNull()
    render({ ...recent, attachments: [] })
    expect(badge()).toBeNull()
    render({ ...recent, communityId: 42 })
    expect(badge()).toBeNull()
    for (const createdAt of ['invalid', '2026-12-04T08:00:00Z', '2026-12-04T10:00:00Z']) {
      render({ ...recent, createdAt })
      expect(badge()).toBeNull()
    }
  } finally {
    act(() => root.unmount())
    vi.useRealTimers()
    vi.unstubAllGlobals()
  }
})