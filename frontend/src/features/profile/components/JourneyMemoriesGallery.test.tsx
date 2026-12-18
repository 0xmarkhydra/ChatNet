// @vitest-environment jsdom
import { act, type ComponentProps } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, describe, expect, it, vi } from 'vitest'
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

function mount(posts: Post[], publicOnly = false, localAlbum?: ComponentProps<typeof ProfileTravelPlaces>['localAlbum']) {
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const onOpen = vi.fn()
  const render = (next: Post[]) => act(() => root.render(
    <UiLocaleContext.Provider value={{ locale: 'en' }}>
      <ProfileTravelPlaces localAlbum={localAlbum} posts={next} gallery showMap={false} publicOnly={publicOnly}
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
  afterEach(() => vi.restoreAllMocks())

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
      expect(view.onOpen).not.toHaveBeenCalled()
      act(() => window.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowRight', bubbles: true })))
      expect(document.querySelector('[role="dialog"] img')?.getAttribute('src')).toContain('photo-2.jpg')
      act(() => window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })))
      expect(document.querySelector('[role="dialog"]')).toBeNull()
      view.click(t('profile.travelOpenPost') + ' · Hoi An')
      expect(view.onOpen).toHaveBeenCalledWith(second)
    } finally { view.cleanup() }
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
