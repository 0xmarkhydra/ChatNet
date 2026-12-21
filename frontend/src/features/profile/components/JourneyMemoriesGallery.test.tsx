// @vitest-environment jsdom
import { act, type ComponentProps } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { createUiTranslator, UiLocaleContext } from '@/shared/i18n/locale'
import type { Post } from '../../feed'
import ProfileTravelPlaces from './ProfileTravelPlaces'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
const t = createUiTranslator('en')
const makePost = (id: number, place: string, visibility = 'public') => ({
  id, visibility, content: '📍 ' + place, createdAt: '2026-12-01T08:00:00Z',
  attachments: [{ id, kind: 'image', storageRef: 'travel-' + id, name: 'photo-' + id + '.jpg',
    sizeBytes: 10, contentType: 'image/jpeg', url: 'https://example.test/photo-' + id + '.jpg' }],
}) as Post

function mount(posts: Post[], publicOnly = false, localAlbum?: ComponentProps<typeof ProfileTravelPlaces>['localAlbum'], compact = false) {
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const onOpen = vi.fn()
  const render = (next: Post[]) => act(() => root.render(
    <UiLocaleContext.Provider value={{ locale: 'en' }}>
      <ProfileTravelPlaces localAlbum={localAlbum} posts={next} gallery showMap={false} publicOnly={publicOnly} compact={compact}
        busy={false} error="" more={false} onOpen={onOpen} onMore={() => {}} onRetry={() => {}} />
    </UiLocaleContext.Provider>,
  ))
  const click = (label: string) => {
    const button = [...host.querySelectorAll('button')].find(node => node.getAttribute('aria-label') === label)
    expect(button).toBeDefined()
    act(() => button!.click())
  }
  render(posts)
  return { host, render, click, onOpen, cleanup: () => { act(() => root.unmount()); host.remove() } }
}

describe('Journey memories gallery', () => {
  const originalScrollTo = Object.getOwnPropertyDescriptor(HTMLElement.prototype, 'scrollTo')
  beforeEach(() => {
    vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
    vi.stubGlobal('matchMedia', () => ({ matches: true }))
    Object.defineProperty(HTMLElement.prototype, 'scrollTo', { configurable: true, value: vi.fn() })
  })
  afterEach(() => {
    vi.restoreAllMocks()
    vi.unstubAllGlobals()
    if (originalScrollTo) Object.defineProperty(HTMLElement.prototype, 'scrollTo', originalScrollTo)
    else Reflect.deleteProperty(HTMLElement.prototype, 'scrollTo')
  })

  it('shows device media only in the owner gallery and never offers to open a post for it', () => {
    const album = {
      enabled: true, unavailable:false, loading:false, more:undefined, syncDevice:vi.fn(), saveDevice:vi.fn(), error: false, save: vi.fn(), remove: vi.fn(), reload: vi.fn(),
      items: [{
        key: 'private', label: 'Private destination', createdAt: '2026-12-01T08:00:00Z', post: null,
        item: { storageRef: 'private', kind: 'image' as const, name: 'private.jpg', contentType: 'image/jpeg',
          sizeBytes: 12, url: 'blob:local-photo' },
      }],
    }
    const owner = mount([], false, album)
    try {
      expect(owner.host.querySelector('article img')?.getAttribute('src')).toBe('blob:local-photo')
      expect(owner.host.innerHTML).not.toContain(t('profile.travelOpenPost'))
      expect(owner.onOpen).not.toHaveBeenCalled()
    } finally { owner.cleanup() }

    const visitor = mount([makePost(1, 'Tokyo')], true, album)
    try {
      expect(visitor.host.textContent).toContain('Tokyo')
      expect(visitor.host.textContent).not.toContain('Private destination')
      expect(visitor.host.innerHTML).not.toContain('blob:local-photo')
    } finally { visitor.cleanup() }
  })

  it('opens the shared viewer, navigates between photos, and preserves the original post action', () => {
    const first = makePost(1, 'Hanoi'), second = makePost(2, 'Hoi An')
    const view = mount([first, second])
    try {
      view.click(t('common.ui.viewMedia') + ' · Hanoi')
      expect(document.querySelector('[role="dialog"] img')?.getAttribute('src')).toContain('photo-1.jpg')
      expect(document.querySelector('[data-slot="media-caption"]')?.textContent).toContain('Hanoi')
      expect(view.onOpen).not.toHaveBeenCalled()
      const viewport = document.querySelector('[data-slot="media-slide"]')!.parentElement!
      Object.defineProperty(viewport, 'clientWidth', { value: 800 })
      act(() => window.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowRight', bubbles: true })))
      expect(viewport.scrollTo).toHaveBeenCalledWith({ left: 800, behavior: 'instant' })
      act(() => { viewport.scrollLeft = 800; viewport.dispatchEvent(new Event('scroll')) })
      expect(document.querySelector('[data-slot="media-slide"][aria-hidden="false"] img')?.getAttribute('src')).toContain('photo-2.jpg')
      expect(document.querySelector('[data-slot="media-caption"]')?.textContent).toContain('Hoi An')
      act(() => window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })))
      expect(document.querySelector('[role="dialog"]')).toBeNull()
      view.click(t('profile.travelOpenPost') + ' · Hoi An')
      expect(view.onOpen).toHaveBeenCalledWith(second)
    } finally { view.cleanup() }
  })

  it('opens recent memories in the fullscreen viewer and dismisses on a downward pull', async () => {
    vi.useFakeTimers()
    const previous = Object.getOwnPropertyDescriptor(HTMLElement.prototype, 'scrollTo')
    Object.defineProperty(HTMLElement.prototype, 'scrollTo', { configurable: true, value: vi.fn() })
    const view = mount([makePost(1, 'Hanoi'), makePost(2, 'Hoi An')], false, undefined, true)
    try {
      view.click(t('common.ui.viewMedia') + ' · Hoi An')
      const dialog = document.querySelector<HTMLElement>('.media-viewer-fullscreen')!
      expect(dialog).not.toBeNull()
      expect(dialog.querySelector('[data-slot="media-slide"][aria-hidden="false"] img')?.getAttribute('src')).toContain('photo-2.jpg')
      expect(dialog.querySelectorAll('[data-slot="media-slide"]')).toHaveLength(2)
      const activeCaption = () => dialog.querySelector('[data-slot="media-caption"]')
      expect(activeCaption()?.textContent).toContain('Hoi An')
      expect(activeCaption()?.closest('[data-slot="media-slide"]')).toBeNull()
      const previousArrow = dialog.querySelector('button[aria-label="' + t('common.ui.previousPhoto') + '"]')
      expect(activeCaption()?.getAttribute('aria-hidden')).toBe('true')
      expect(previousArrow?.classList.contains('opacity-0')).toBe(true)
      act(() => dialog.dispatchEvent(new MouseEvent('pointermove', { bubbles: true })))
      expect(activeCaption()?.getAttribute('aria-hidden')).toBe('false')
      expect(previousArrow?.classList.contains('opacity-100')).toBe(true)
      act(() => vi.advanceTimersByTime(1800))
      expect(activeCaption()?.getAttribute('aria-hidden')).toBe('true')
      expect(previousArrow?.classList.contains('opacity-0')).toBe(true)
      act(() => dialog.dispatchEvent(new MouseEvent('pointermove', { bubbles: true })))
      expect(activeCaption()?.getAttribute('aria-hidden')).toBe('false')
      expect(activeCaption()?.querySelector('time')?.getAttribute('datetime')).toBe('2026-12-01T08:00:00Z')
      const viewport = dialog.querySelector('[data-slot="media-slide"]')!.parentElement!
      Object.defineProperty(viewport, 'clientWidth', { value: 800 })
      act(() => { viewport.scrollLeft = 0; viewport.dispatchEvent(new Event('scroll')) })
      expect(activeCaption()?.textContent).toContain('Hanoi')
      expect(activeCaption()?.getAttribute('aria-hidden')).toBe('true')
      act(() => vi.advanceTimersByTime(100))
      act(() => { viewport.scrollLeft = 100; viewport.dispatchEvent(new Event('scroll')) })
      act(() => vi.advanceTimersByTime(100))
      expect(activeCaption()?.getAttribute('aria-hidden')).toBe('true')
      act(() => vi.advanceTimersByTime(60))
      expect(activeCaption()?.getAttribute('aria-hidden')).toBe('false')
      act(() => dialog.dispatchEvent(new WheelEvent('wheel', { deltaY: -300, bubbles: true, cancelable: true })))
      act(() => vi.advanceTimersByTime(300))
      expect(document.querySelector('.media-viewer-fullscreen')).toBeNull()
      expect(view.onOpen).not.toHaveBeenCalled()
    } finally {
      view.cleanup()
      if (previous) Object.defineProperty(HTMLElement.prototype, 'scrollTo', previous)
      else Reflect.deleteProperty(HTMLElement.prototype, 'scrollTo')
      vi.useRealTimers()
    }
  })

  it('switches between grid and list without losing the media selection', () => {
    const view = mount([makePost(1, 'Hanoi'), makePost(2, 'Hoi An')])
    try {
      const toggle = () => view.host.querySelector<HTMLButtonElement>('button[aria-label="'+t('profile.previewChangeLayout')+'"]')!
      expect(toggle().getAttribute('aria-pressed')).toBe('false')
      view.click(t('profile.previewChangeLayout'))
      expect(toggle().getAttribute('aria-pressed')).toBe('true')
      expect(view.host.querySelectorAll('article')).toHaveLength(2)
      view.click(t('common.ui.viewMedia') + ' · Hanoi')
      expect(document.querySelector('[role="dialog"] img')?.getAttribute('src')).toContain('photo-1.jpg')
    } finally { view.cleanup() }
  })

  it('filters locations and closes the viewer if the selected public post becomes private', () => {
    const first = makePost(1, 'Hanoi'), second = makePost(2, 'Hoi An')
    const view = mount([first, second], true)
    try {
      const select = view.host.querySelector('select')!
      act(() => { select.value = 'Hanoi'; select.dispatchEvent(new Event('change', { bubbles: true })) })
      expect(view.host.querySelector('img[src*="photo-2.jpg"]')).toBeNull()
      view.click(t('common.ui.viewMedia') + ' · Hanoi')
      expect(document.querySelector('[role="dialog"]')).not.toBeNull()
      view.render([makePost(1, 'Hanoi', 'private'), second])
      expect(document.querySelector('[role="dialog"]')).toBeNull()
      expect(document.querySelector('img[src*="photo-1.jpg"]')).toBeNull()
      view.render([first, second])
      expect(document.querySelector('[role="dialog"]')).toBeNull()
    } finally { view.cleanup() }
  })
})
