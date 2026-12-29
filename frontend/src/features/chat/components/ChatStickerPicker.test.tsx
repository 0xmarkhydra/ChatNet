// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, expect, it, vi } from 'vitest'
import { UiLocaleContext, createUiTranslator } from '@/shared/i18n/locale'
import { gifPack, isPackStickerFile, readLibrary, stickerPacks } from '../utils/stickerPacks'
import ChatStickerPicker from './ChatStickerPicker'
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

it('keeps the chosen pack and favorites through language changes, scoped to one user', () => {
  const root = mount()
  function show(locale: string, userId = 1) {
    act(() => root.render(<UiLocaleContext.Provider value={{ locale }}>
      <ChatStickerPicker disabled={false} userId={userId} onSelect={vi.fn()} />
    </UiLocaleContext.Provider>))
  }
  show('en')
  act(() => container.querySelector<HTMLButtonElement>('[aria-label="Mochi the bunny"]')!.click())
  act(() => container.querySelector<HTMLButtonElement>('section button[aria-pressed]')!.click())
  for (const locale of ['vi', 'en', 'zh', 'ja', 'ko']) {
    show(locale)
    const t = createUiTranslator(locale)
    expect(container.textContent).toContain(t('chat.packStill'))
    const images = [...container.querySelectorAll('section img')]
    expect(images).toHaveLength(12)
    expect(images.every(image => image.getAttribute('src')?.includes('/mochi-'))).toBe(true)
    const name = t('chat.packMochi') + ' · ' + t('chat.packHello')
    expect(container.querySelector('section button[aria-pressed=true]')?.getAttribute('aria-label')).toBe(t('chat.packFavorite', { name }))
  }
  show('en', 2)
  act(() => container.querySelector<HTMLButtonElement>('[aria-label="Favorites"]')!.click())
  for (const locale of ['vi', 'en', 'zh', 'ja', 'ko']) {
    show(locale, 2)
    expect(container.textContent).toContain(createUiTranslator(locale)('chat.packFavoriteEmpty'))
  }
  expect(readLibrary('soco.stickers.1.stickers').favorites).toEqual(['mochi-hello'])
  act(() => root.unmount())
})

it('searches across packs without mixing rows and sends original files even without GIPHY', async () => {
  const root = mount()
  const onSelect = vi.fn()
  const mockFetch = vi.fn(async (src: string) => {
    const type = src.endsWith('.gif') ? 'image/gif' : 'image/webp'
    return { ok: true, blob: async () => new Blob(['original'], { type }) }
  })
  vi.stubGlobal('fetch', mockFetch)
  act(() => root.render(<ChatStickerPicker disabled={false} onSelect={onSelect} />))
  const input = container.querySelector('input')!
  act(() => {
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')!.set!.call(input, 'cuoi')
    input.dispatchEvent(new Event('input', { bubbles: true }))
  })
  expect(container.querySelectorAll('section')).toHaveLength(stickerPacks.length)
  expect(container.querySelectorAll('section img')).toHaveLength(stickerPacks.length)
  await act(async () => { container.querySelector<HTMLButtonElement>('section button')!.click() })
  expect(onSelect.mock.calls[0][0]).toMatchObject({ name: 'sovo-miso-laugh.webp', type: 'image/webp', size: 8 })
  expect(isPackStickerFile(onSelect.mock.calls[0][0].name)).toBe(true)
  expect(isPackStickerFile('sovo-other-photo.webp')).toBe(false)
  expect(readLibrary('soco.stickers.guest.stickers').recent).toEqual(['miso-laugh'])
  act(() => root.render(<GiphyPicker disabled={false} onFile={onSelect} onSelect={vi.fn()} />))
  expect(container.querySelectorAll('section img')).toHaveLength(gifPack.items.length)
  await act(async () => { container.querySelector<HTMLButtonElement>('section button')!.click() })
  expect(onSelect.mock.calls[1][0]).toMatchObject({ name: 'sovo-loops-hello.gif', type: 'image/gif', size: 8 })
  act(() => root.unmount())
})

it('resolves legacy GIPHY ids and only known built-in IDs from local storage', () => {
  localStorage.setItem('shelf', JSON.stringify({ recent: ['giphy-cat', 'giphy-cat', 'bad', 'mint-ok', '../a', null] }))
  expect(readLibrary('shelf').recent).toEqual(['giphy-cat', 'mint-ok'])
})

it('keeps saved online media in GIFs and only shows matching static pack IDs in stickers', () => {
  localStorage.setItem('soco.stickers.5', JSON.stringify({ favorites: ['giphy-cat', 'mochi-hello'] }))
  const root = mount()
  const onSelect = vi.fn()
  const favorite = () => act(() => container.querySelector<HTMLButtonElement>('[aria-label="Favorites"]')!.click())
  act(() => root.render(<UiLocaleContext.Provider value={{locale:'en'}}>
    <ChatStickerPicker userId={5} onSelect={onSelect} disabled={false} />
  </UiLocaleContext.Provider>))
  favorite()
  expect(container.querySelectorAll('section img')).toHaveLength(1)
  expect(container.querySelector('section img')?.getAttribute('src')).toContain('mochi-hello.webp')
  expect(container.textContent).not.toContain('GIPHY')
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
    act(() => root.render(<ChatStickerPicker onSelect={onSelect} disabled={false} />))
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
