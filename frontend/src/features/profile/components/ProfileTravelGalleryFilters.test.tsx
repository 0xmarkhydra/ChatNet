// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterAll, beforeAll, describe, expect, it, vi } from 'vitest'
import { createUiTranslator, UiLocaleContext } from '@/shared/i18n/locale'
import type { Post } from '../../feed'
import ProfileTravelPlaces from './ProfileTravelPlaces'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
const originalScrollTo = Object.getOwnPropertyDescriptor(HTMLElement.prototype, 'scrollTo')
beforeAll(() => Object.defineProperty(HTMLElement.prototype, 'scrollTo', { configurable: true, value: vi.fn() }))
afterAll(() => {
  vi.unstubAllGlobals()
  if (originalScrollTo) Object.defineProperty(HTMLElement.prototype, 'scrollTo', originalScrollTo)
  else Reflect.deleteProperty(HTMLElement.prototype, 'scrollTo')
})

const posts = [
  { id: 1, visibility: 'public', content: '📍 Hội An', createdAt: '2026-12-01T08:00:00Z',
    attachments: [
      { id: 11, storageRef: 'photo', name: 'photo.jpg', sizeBytes: 10, contentType: 'image/jpeg', kind: 'image', url: 'https://example.test/photo.jpg' },
      { id: 12, storageRef: 'movie', name: 'movie.mp4', sizeBytes: 10, contentType: 'video/mp4', kind: 'video', url: 'https://example.test/movie.mp4' },
    ] },
  { id: 2, visibility: 'public', content: '📍 Hà Nội', createdAt: '2026-12-02T08:00:00Z',
    attachments: [{ id: 21, storageRef: 'other', name: 'other.jpg', sizeBytes: 10, contentType: 'image/jpeg', kind: 'image', url: 'https://example.test/other.jpg' }] },
] as Post[]

describe('journey gallery mixed media filters', () => {
  it.each(['vi', 'en', 'zh', 'ja', 'ko'])('combines place and media filters and opens the video viewer in %s', locale => {
    const t = createUiTranslator(locale)
    const host = document.createElement('div')
    document.body.append(host)
    const root = createRoot(host)
    const onOpen = vi.fn()
    const clickFilter = (text: string) => {
      const button = [...host.querySelectorAll('button[aria-pressed]')].find(node => node.textContent?.startsWith(text))
      expect(button).toBeDefined()
      act(() => (button as HTMLButtonElement).click())
    }
    try {
      act(() => root.render(<UiLocaleContext.Provider value={{ locale }}>
        <ProfileTravelPlaces posts={posts} showMap={false} gallery busy={false}
          error="" more={false} onOpen={onOpen} onMore={() => {}} onRetry={() => {}} />
      </UiLocaleContext.Provider>))
      expect(host.querySelectorAll('img')).toHaveLength(2)
      expect(host.querySelectorAll('video')).toHaveLength(1)
      clickFilter(t('profile.travelFilterVideos'))
      expect(host.querySelectorAll('img')).toHaveLength(0)
      expect(host.querySelectorAll('video')).toHaveLength(1)
      const select = host.querySelector('select')!
      act(() => { select.value = 'Hà Nội'; select.dispatchEvent(new Event('change', { bubbles: true })) })
      expect(host.querySelectorAll('video')).toHaveLength(0)
      expect(host.textContent).toContain(t('profile.travelNoResults'))
      clickFilter(t('profile.travelFilterPhotos'))
      expect(host.querySelectorAll('img[src*="other.jpg"]')).toHaveLength(1)
      expect(host.querySelector('img[src*="photo.jpg"]')).toBeNull()
      act(() => { select.value = 'Hội An'; select.dispatchEvent(new Event('change', { bubbles: true })) })
      clickFilter(t('profile.travelFilterVideos'))
      const open = [...host.querySelectorAll('button')].find(node => node.getAttribute('aria-label') === t('common.ui.viewMedia') + ' · Hội An')
      expect(open).toBeDefined()
      act(() => open!.click())
      const video = document.querySelector<HTMLVideoElement>('[role="dialog"] video')
      expect(video?.getAttribute('src')).toContain('movie.mp4')
      expect(video?.controls).toBe(false)
      expect(document.querySelector('[data-slot="custom-video-player"]')).not.toBeNull()
      expect(onOpen).not.toHaveBeenCalled()
      act(() => window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })))
      expect(document.querySelector('[role="dialog"]')).toBeNull()
    } finally {
      act(() => root.unmount())
      host.remove()
    }
  })
})
