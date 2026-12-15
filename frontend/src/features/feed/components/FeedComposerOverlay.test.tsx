// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import FeedComposerOverlay from './FeedComposerOverlay'
import { UiLocaleContext } from '@/shared/i18n/locale'
import type { Post } from '../types'

it('uses the branded full-screen composer only for new mobile Newsfeed posts', () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  let mobile = true
  vi.stubGlobal('matchMedia', vi.fn(() => ({ matches: mobile, addEventListener: vi.fn(), removeEventListener: vi.fn() })))
  const proto = HTMLDialogElement.prototype
  const originalShow = Object.getOwnPropertyDescriptor(proto, 'showModal')
  const originalClose = Object.getOwnPropertyDescriptor(proto, 'close')
  Object.defineProperty(proto, 'showModal', { configurable: true, value(this: HTMLDialogElement) { this.open = true } })
  Object.defineProperty(proto, 'close', { configurable: true, value(this: HTMLDialogElement) { this.open = false } })
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const close = vi.fn()
  const setCheckIn = vi.fn()
  const render = (editingPost: Post | null = null) => act(() => root.render(
    <UiLocaleContext.Provider value={{ locale: 'en' }}>
      <FeedComposerOverlay editingPost={editingPost} mediaUploading={null} pendingPost={null}
        postComposer={<div>Draft</div>} postEditBusy={false} restoreDraftAfterEdit={vi.fn()}
        setFeedCheckInOpen={setCheckIn} setFeedComposerOpen={close} />
    </UiLocaleContext.Provider>
  ))
  try {
    render()
    const dialog = host.querySelector('dialog')!
    expect(dialog.open).toBe(true)
    expect(dialog.dataset.slot).toBe('newsfeed-fullscreen-composer')
    expect(dialog.classList.contains('h-dvh')).toBe(true)
    expect(dialog.querySelector('h2')?.textContent?.trim()).toBe('SOVO')
    expect(dialog.querySelector('img')?.getAttribute('src')).toBe('/soco-mark.svg')
    act(() => dialog.querySelector<HTMLButtonElement>('[data-slot="composer-close"]')!.click())
    expect(close).toHaveBeenCalledWith(false)
    expect(setCheckIn).toHaveBeenCalledWith(false)
    render({ id: 1 } as Post)
    expect(dialog.dataset.slot).toBe('post-composer-dialog')
    expect(dialog.querySelector('img')).toBeNull()
    mobile = false
    render()
    expect(dialog.dataset.slot).toBe('post-composer-dialog')
    expect(dialog.classList.contains('max-w-140')).toBe(true)
    expect(dialog.querySelector('img')).toBeNull()
  } finally {
    act(() => root.unmount())
    host.remove()
    if (originalShow) Object.defineProperty(proto, 'showModal', originalShow)
    else Reflect.deleteProperty(proto, 'showModal')
    if (originalClose) Object.defineProperty(proto, 'close', originalClose)
    else Reflect.deleteProperty(proto, 'close')
    vi.unstubAllGlobals()
  }
})