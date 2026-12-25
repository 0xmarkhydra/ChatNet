// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { UiLocaleContext } from '@/shared/i18n/locale'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import { findCountryStamp, PASSPORT_DESIGNS } from '../utils/passportDesigns'
import JourneyPassportBook from './JourneyPassportBook'

const passport = (status = 'ready') => ({
  data: { geographyStatus: status, visibility: 'private', provincesVisited: 1, provincesTotal: 34, countriesCount: 1,
    provinces: [{ code: '01', firstVisitedAt: '2026-01-12T00:00:00Z' }], countries: [{ code: 'JP', firstVisitedAt: '2026-02-12T00:00:00Z' }] },
  catalog: { provinces: [{ code: '01', name: 'Hà Nội' }] },
}) as unknown as TravelPassportState

let root: Root, host: HTMLElement
const show = async (locale: string, state = passport(), onCheckIn = vi.fn()) => {
  await act(async () => root.render(<UiLocaleContext.Provider value={{ locale } as never}><JourneyPassportBook passport={state} username="minhanh" onCheckIn={onCheckIn} onPlaces={vi.fn()} /></UiLocaleContext.Provider>))
  return onCheckIn
}
const button = (name: string) => [...host.querySelectorAll('button')].find(b => (b.getAttribute('aria-label') ?? b.textContent ?? '').includes(name))
const press = (name: string) => act(async () => button(name)!.click())

beforeEach(() => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  host = document.body.appendChild(document.createElement('div'))
  root = createRoot(host)
  vi.stubGlobal('matchMedia', () => ({ matches: true, addEventListener() {}, removeEventListener() {} }))
  vi.stubGlobal('ResizeObserver', class { observe() {} disconnect() {} })
  vi.spyOn(HTMLElement.prototype, 'clientWidth', 'get').mockReturnValue(1000)
})
afterEach(async () => { await act(async () => root.unmount()); host.remove(); vi.unstubAllGlobals(); vi.restoreAllMocks() })

describe('JourneyPassportBook', () => {
  it('has one stamp drawing for each province', () => {
    expect(new Set(PASSPORT_DESIGNS.map(design => design.stamp)).size).toBe(34)
    expect(PASSPORT_DESIGNS.every(design => design.stamp)).toBe(true)
  })

  it('has a stamp drawing for 195 countries only', () => {
    expect(Object.keys(import.meta.glob('../assets/stamps/world/*.svg'))).toHaveLength(195)
    expect(findCountryStamp('VN')).toContain('VN.svg')
    expect(findCountryStamp('HK')).toBeUndefined()
  })

  it.each([
    ['vi', 'Mở hộ chiếu', 'Trang sau'], ['en', 'Open passport', 'Next page'], ['zh', '打开护照', '下一页'],
    ['ja', 'パスポートを開く', '次のページ'], ['ko', '여권 열기', '다음 페이지'],
  ])('opens and turns pages in %s', async (locale, open, next) => {
    await show(locale)
    await press(open)
    // The inside of the cover is empty and the first page is the identity page.
    expect(host.querySelector('[data-side=left]')?.textContent).toBe('')
    expect(host.querySelector('dl')).toBeTruthy()
    await press(next)
    expect(button('Hà Nội')?.querySelector<HTMLElement>('[aria-hidden]')?.style.maskImage).toContain('stamps/01.svg')
    await press(next)
    expect(button('Hà Nội')).toBeUndefined()
    // Country stamps follow after the two number pages.
    expect(host.querySelector<HTMLElement>('[style*="stamps/world/JP.svg"]')).toBeTruthy()
  })

  it('starts a check-in and opens a visit from the stamp page', async () => {
    const onCheckIn = await show('vi')
    await act(async () => { button('Mở hộ chiếu')!.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowRight', bubbles: true })) })
    await press('Trang sau')
    await press('Check-in')
    expect(onCheckIn).toHaveBeenCalledOnce()
    await press('Hà Nội')
    expect(document.querySelector('[role=dialog]')?.textContent).toContain('Hà Nội')
  })

  it('remembers the cover material', async () => {
    await show('vi')
    await press('Nhựa')
    expect(button('Nhựa')?.getAttribute('aria-pressed')).toBe('true')
    expect(localStorage.getItem('chatnet-passport-material')).toBe('plastic')
    localStorage.clear()
  })

  it('puts a province design on both covers and remembers it', async () => {
    await show('vi')
    await press('Đổi mẫu hộ chiếu')
    const dialog = document.querySelector('[role=dialog]')!
    const option = (name: string) => [...dialog.querySelectorAll('button')].find(b => b.textContent?.includes(name))
    expect(dialog.querySelectorAll('img')).toHaveLength(34)
    await act(async () => option('Miền Nam')!.click())
    expect(option('Hà Nội')).toBeUndefined()
    await act(async () => option('Cần Thơ')!.click())
    expect(document.querySelector('[role=dialog]')).toBeNull()
    const pictures = [...host.querySelectorAll('img')].map(img => img.src)
    expect(pictures).toHaveLength(2)
    expect(new Set(pictures).size).toBe(1)
    expect(host.querySelector('section')!.style.getPropertyValue('--cover')).toContain('amber-400')
    expect(localStorage.getItem('chatnet-passport-design')).toBe('92')
    localStorage.clear()
  })

  it('explains unavailable places and hides check-in', async () => {
    await show('vi', passport('unavailable'))
    await press('Mở hộ chiếu')
    await press('Trang sau')
    expect(button('Check-in')).toBeUndefined()
  })
})
