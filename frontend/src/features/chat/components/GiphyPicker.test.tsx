// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, expect, it, vi } from 'vitest'
import { UiLocaleContext } from '@/shared/i18n/locale'
import { gifPack, isPackStickerFile, readLibrary } from '../utils/stickerPacks'
import GiphyPicker from './GiphyPicker'

vi.mock('../api/giphy', () => ({ giphyConfigured: false }))

const container = document.createElement('div')
const mount = () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const root = createRoot(container)
  return root
}
afterEach(() => {
  vi.unstubAllGlobals()
  localStorage.clear()
})

it('sends the original local GIF file even without GIPHY and marks pack sticker names', async () => {
  const root = mount()
  const onSelect = vi.fn()
  const mockFetch = vi.fn(async (src: string) => {
    const type = src.endsWith('.gif') ? 'image/gif' : 'image/webp'
    return { ok: true, blob: async () => new Blob(['original'], { type }) }
  })
  vi.stubGlobal('fetch', mockFetch)
  act(() => root.render(<GiphyPicker disabled={false} onFile={onSelect} onSelect={vi.fn()} />))
  expect(container.querySelectorAll('section img')).toHaveLength(gifPack.items.length)
  await act(async () => { container.querySelector<HTMLButtonElement>('section button')!.click() })
  expect(onSelect.mock.calls[0][0]).toMatchObject({ name: 'sovo-loops-hello.gif', type: 'image/gif', size: 8 })
  expect(isPackStickerFile('sovo-miso-laugh.webp')).toBe(true)
  expect(isPackStickerFile('sovo-other-photo.webp')).toBe(false)
  act(() => root.unmount())
})

it('resolves legacy GIPHY ids and only known built-in IDs from local storage', () => {
  localStorage.setItem('shelf', JSON.stringify({ recent: ['giphy-cat', 'giphy-cat', 'bad', 'mint-ok', '../a', null] }))
  expect(readLibrary('shelf').recent).toEqual(['giphy-cat', 'mint-ok'])
})

it('keeps saved online media in GIFs beside local pack favorites', () => {
  localStorage.setItem('soco.stickers.5', JSON.stringify({ favorites: ['giphy-cat', 'mochi-hello'] }))
  const root = mount()
  const onSelect = vi.fn()
  const favorite = () => act(() => container.querySelector<HTMLButtonElement>('[aria-label="Favorites"]')!.click())
  act(() => root.render(<UiLocaleContext.Provider value={{locale:'en'}}>
    <GiphyPicker userId={5} onSelect={onSelect} disabled={false} onFile={onSelect} />
  </UiLocaleContext.Provider>))
  act(() => container.querySelector<HTMLButtonElement>('section button[aria-pressed]')!.click())
  favorite()
  expect(container.querySelectorAll('section img')).toHaveLength(1)
  expect(container.querySelector('section img')?.getAttribute('src')).toContain('loops-hello.gif')
  expect(readLibrary('soco.stickers.5.gifs').favorites).toEqual(['loops-hello', 'giphy-cat'])
  expect(onSelect).not.toHaveBeenCalled()
  act(() => root.unmount())
})

it('opens a preview without sending and cancels the hold on scroll', () => {
  const root = mount()
  const onSelect = vi.fn()
  vi.useFakeTimers()
  const modal = vi.fn()
  const original = Object.getOwnPropertyDescriptor(HTMLDialogElement.prototype, 'showModal')
  Object.defineProperty(HTMLDialogElement.prototype, 'showModal', { value: modal, configurable: true })
  try {
    act(() => root.render(<GiphyPicker disabled={false} onFile={onSelect} onSelect={vi.fn()} />))
    const button = container.querySelector<HTMLButtonElement>('section button')!
    const down = () => button.dispatchEvent(Object.assign(new MouseEvent('pointerdown', { bubbles: true }), { isPrimary: true }))
    act(() => {
      down()
      button.dispatchEvent(new MouseEvent('pointermove', { clientY: 24, bubbles: true }))
      vi.advanceTimersByTime(500)
    })
    expect(modal).not.toHaveBeenCalled()
    act(() => { down(); vi.advanceTimersByTime(500) })
    expect(modal).toHaveBeenCalledOnce()
    act(() => { button.dispatchEvent(new MouseEvent('click', { detail:1, bubbles:true })) })
    expect(onSelect).not.toHaveBeenCalled()
  } finally {
    act(() => root.unmount())
    if (original) Object.defineProperty(HTMLDialogElement.prototype, 'showModal', original)
    else Reflect.deleteProperty(HTMLDialogElement.prototype, 'showModal')
    vi.useRealTimers()
  }
})
