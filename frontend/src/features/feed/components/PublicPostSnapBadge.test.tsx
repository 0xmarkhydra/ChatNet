// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import { UiLocaleContext } from '@/shared/i18n/locale'
import type { Post } from '../types'
import { PostCardHeader } from './PostCardSections'

it('keeps SNAP on direct camera photos permanently in both layouts, regardless of post age', () => {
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
  const badge = () => host.querySelector('[data-slot="public-post-snap"]')
  try {
    for (const layout of ['classic', 'thread'] as const) {
      for (const [locale, label] of [
        ['vi', 'Chụp trực tiếp bằng camera SOVO'], ['en', 'Captured with SOVO camera'], ['zh', '使用 SOVO 相机拍摄'],
        ['ja', 'SOVO カメラで撮影'], ['ko', 'SOVO 카메라로 촬영'],
      ] as const) {
        render(post, layout, locale)
        expect(badge()?.textContent).toBe('SNAP')
        expect(badge()?.getAttribute('title')).toBe(label)
      }
    }
    act(() => vi.advanceTimersByTime(30 * 24 * 60 * 60 * 1000))
    expect(badge()).not.toBeNull()
    render(post)
    expect(badge()).not.toBeNull()
    render({ ...post, cameraCapturedAt: '2026-12-03T08:00:00Z' })
    expect(badge()).not.toBeNull()
    for (const visibility of ['friends', 'private', undefined] as const) {
      render({ ...post, visibility })
      expect(badge()).toBeNull()
    }
    for (const photoSource of ['library', undefined] as const) {
      render({ ...post, photoSource })
      expect(badge()).toBeNull()
    }
    render({ ...post, attachments: [] })
    expect(badge()).toBeNull()
    render({ ...post, communityId: 42 })
    expect(badge()).toBeNull()
    for (const cameraCapturedAt of ['invalid', undefined, '2026-12-04T10:00:00Z']) {
      render({ ...post, cameraCapturedAt })
      expect(badge()).toBeNull()
    }
  } finally {
    act(() => root.unmount())
    vi.useRealTimers()
    vi.unstubAllGlobals()
  }
})
