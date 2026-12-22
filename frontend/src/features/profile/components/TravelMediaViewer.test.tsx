// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { UiLocaleContext, createUiTranslator } from '@/shared/i18n/locale'
import { Dialog, DialogContent, DialogTitle } from '@/shared/ui/dialog'
import { TravelPhotoGrid, TravelPhotoOpener, type TravelMedia } from './TravelMediaViewer'

const t = createUiTranslator('en')
const photos: TravelMedia[] = [
  { storageRef: 'one', name: 'first.jpg', kind: 'image', contentType: 'image/jpeg', sizeBytes: 10, url: '/first.jpg', location: 'Nha Trang', date: '2026-12-01' },
  { storageRef: 'two', name: 'second.jpg', kind: 'image', contentType: 'image/jpeg', sizeBytes: 10, url: '/second.jpg', location: 'Ha Noi', date: '2026-12-03' },
]
const originalScrollTo = Object.getOwnPropertyDescriptor(HTMLElement.prototype, 'scrollTo')
beforeEach(() => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  Object.defineProperty(HTMLElement.prototype, 'scrollTo', { configurable: true, value: vi.fn() })
})
afterEach(() => {
  vi.unstubAllGlobals()
  if (originalScrollTo) Object.defineProperty(HTMLElement.prototype, 'scrollTo', originalScrollTo)
  else Reflect.deleteProperty(HTMLElement.prototype, 'scrollTo')
})
const mount = () => {
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  return { host, render: (children: React.ReactNode) => act(() => root.render(<UiLocaleContext.Provider value={{ locale: 'en' }}>{children}</UiLocaleContext.Provider>)), cleanup: () => { act(() => root.unmount()); host.remove() } }
}

describe('travel photo entry points', () => {
  it('opens the correct cover photo and retains per-photo metadata on scroll', () => {
    const view = mount()
    try {
      view.render(<TravelPhotoOpener items={photos} initialIndex={1}/>)
      act(() => view.host.querySelector('button')!.click())
      const viewer = document.querySelector('.media-viewer-fullscreen')!
      expect(viewer.querySelector('[data-slot="media-slide"][aria-hidden="false"] img')?.getAttribute('src')).toBe('/second.jpg')
      const caption = () => viewer.querySelector('[data-slot="media-caption"]')
      expect(caption()?.textContent).toContain('Ha Noi')
      expect(caption()?.querySelector('time')?.getAttribute('datetime')).toBe('2026-12-03')
      const viewport = viewer.querySelector('[data-slot="media-slide"]')!.parentElement!
      Object.defineProperty(viewport, 'clientWidth', { value: 800 })
      act(() => { viewport.scrollLeft = 0; viewport.dispatchEvent(new Event('scroll')) })
      expect(caption()?.textContent).toContain('Nha Trang')
      expect(caption()?.querySelector('time')?.getAttribute('datetime')).toBe('2026-12-01')
      act(() => window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })))
      expect(document.querySelector('.media-viewer-fullscreen')).toBeNull()
    } finally { view.cleanup() }
  })

  it('opens a stage photo without replacing its parent details dialog', () => {
    const view = mount()
    try {
      view.render(<Dialog open><DialogContent aria-describedby={undefined}><DialogTitle>Trip details</DialogTitle>
        <TravelPhotoGrid modal photos={photos} location="Nha Trang" date="2026-12-02" />
      </DialogContent></Dialog>)
      const button = [...document.querySelectorAll('button')].find(el => el.getAttribute('aria-label') === t('common.ui.viewMedia') + ' second.jpg')!
      expect(button).toBeDefined()
      act(() => button.click())
      const viewer = document.querySelector('.media-viewer-fullscreen')!
      expect(viewer.querySelector('[data-slot="media-slide"][aria-hidden="false"] img')?.getAttribute('src')).toBe('/second.jpg')
      expect(viewer.querySelector('[data-slot="media-caption"]')?.textContent).toContain('Nha Trang')
      expect(viewer.querySelector('time')?.getAttribute('datetime')).toBe('2026-12-02')
      act(() => window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })))
      expect(document.querySelector('.media-viewer-fullscreen')).toBeNull()
      expect(document.querySelector('[data-slot="dialog-content"]')?.textContent).toContain('Trip details')
    } finally { view.cleanup() }
  })
})
