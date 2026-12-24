// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterAll, beforeAll, describe, expect, it, vi } from 'vitest'
import { createUiTranslator, UiLocaleContext } from '@/shared/i18n/locale'
import JourneyNotes from './JourneyNotes'
import JourneyHighlights from './JourneyHighlights'
import type { TravelPassportState } from '../hooks/useTravelPassport'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
const originalScrollTo = Object.getOwnPropertyDescriptor(HTMLElement.prototype, 'scrollTo')
beforeAll(() => Object.defineProperty(HTMLElement.prototype, 'scrollTo', { configurable: true, value: vi.fn() }))
afterAll(() => {
  vi.unstubAllGlobals()
  if (originalScrollTo) Object.defineProperty(HTMLElement.prototype, 'scrollTo', originalScrollTo)
  else Reflect.deleteProperty(HTMLElement.prototype, 'scrollTo')
})
const passport: TravelPassportState = { data: null, catalog: null, busy: false, error: false, retry() {} }
const notes = [
  { id: '1', day: '2026-12-02', note: '# Hanoi journal\n\u{1f4cd} Hanoi [map:21.03,105.85]\n\nMorning', photos: [{kind:'image',storageRef:'sample',name:'morning.jpg',sizeBytes:5,contentType:'image/jpeg',url:'/morning.jpg'}], shared: false, updatedAt: '2026-12-02T00:00:00Z' },
  { id: '2', day: '2026-12-01', note: 'Hoi An journal', shared: true, updatedAt: '2026-12-01T00:00:00Z' },
]
describe('journey journal and annual summary', () => {
  it('selects and searches actual notes and preserves read-only privacy', async () => {
    const host = document.createElement('div')
    document.body.append(host)
    const root = createRoot(host)
    const request = vi.fn(async () => Response.json({ notes, nextCursor: null }))
    const render = (readOnly = false) => act(async () => root.render(<UiLocaleContext.Provider value={{ locale: 'en' }}>
      <JourneyNotes key={String(readOnly)} request={request} username="journal-test" readOnly={readOnly}/>
    </UiLocaleContext.Provider>))
    try {
      await render()
      expect(host.querySelector('article')?.textContent).toContain('Hanoi journal')
      expect(host.querySelector('article img')?.getAttribute('src')).toBe('/morning.jpg')
      expect(host.querySelector('article a')?.getAttribute('href')).toContain('21.03')
      expect(host.querySelector('article')?.textContent).not.toContain('[map:')
      const photo = host.querySelector<HTMLButtonElement>('article button[aria-label="' + createUiTranslator('en')('common.ui.viewMedia') + ' morning.jpg"]')!
      expect(photo).not.toBeNull()
      act(() => photo.click())
      const viewer = document.querySelector('.media-viewer-fullscreen')!
      expect(viewer.querySelector('[data-slot="media-caption"]')?.textContent).toContain('Hanoi')
      expect(viewer.querySelector('time')?.getAttribute('datetime')).toBe('2026-12-02')
      act(() => window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })))
      expect(document.querySelector('.media-viewer-fullscreen')).toBeNull()
      const choice = [...host.querySelectorAll('button[aria-pressed]')].find(b => b.textContent?.includes('Hoi An journal'))
      expect(choice).toBeDefined()
      act(() => (choice as HTMLButtonElement).click())
      expect(host.querySelector('article')?.textContent).toContain('Hoi An journal')
      const input = host.querySelector<HTMLInputElement>('input')
      expect(input).not.toBeNull()
      const setValue = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')!.set!
      act(() => {
        setValue.call(input, 'Hanoi')
        input!.dispatchEvent(new Event('input', { bubbles: true }))
      })
      expect(host.querySelector('article')?.textContent).toContain('Hanoi journal')
      expect(host.textContent).not.toContain('Hoi An journal')
      await render(true)
      expect(host.textContent).not.toContain('Hanoi journal')
      expect(host.querySelector('article')?.textContent).toContain('Hoi An journal')
      expect([...host.querySelectorAll('button')].some(b => b.textContent === createUiTranslator('en')('common.edit'))).toBe(false)
    } finally { await act(async () => root.unmount()); host.remove() }
  })
  it('explains an annual recap with no data instead of an empty cover', () => {
    const host = document.createElement('div')
    const root = createRoot(host)
    const t = createUiTranslator('en')
    act(() => root.render(<UiLocaleContext.Provider value={{ locale: 'en' }}>
      <JourneyHighlights annual annualData={{ status: 'ready', years: [], retry() {} }} passport={passport} posts={[]} more={false} busy={false} error="" onOpen={()=>{}} onRetry={()=>{}} onMore={()=>{}} go={()=>{}}/>
    </UiLocaleContext.Provider>))
    expect(host.textContent).toContain(t('profile.travelEmpty'))
    expect(host.textContent).not.toContain(t('profile.yearReplay'))
    act(() => root.unmount())
  })
  it.each(['vi', 'en', 'zh', 'ja', 'ko'])('uses authoritative annual counts and switches year in %s', locale => {
    const host = document.createElement('div')
    document.body.append(host)
    const root = createRoot(host)
    const t = createUiTranslator(locale)
    const annualData = { status: 'ready' as const, years: [{ year: 2026, tripsCount: 3, memoriesCount: 8, checkinsCount: 27 }, { year: 2025, tripsCount: 1, memoriesCount: 4, checkinsCount: 13 }], retry() {} }
    try {
      act(() => root.render(<UiLocaleContext.Provider value={{ locale }}>
        <JourneyHighlights annual annualData={annualData} passport={passport} posts={[]} more={false} busy={false} error="" onOpen={()=>{}} onRetry={()=>{}} onMore={()=>{}} go={()=>{}}/>
      </UiLocaleContext.Provider>))
      const checkins = () => [...host.querySelectorAll('strong')].find(el => el.nextElementSibling?.textContent === t('profile.travelCheckIn'))
      expect(checkins()?.textContent).toBe('27')
      const older = [...host.querySelectorAll('button')].find(b => b.textContent === '2025')!
      act(() => older.click())
      expect(checkins()?.textContent).toBe('13')
      const share = [...host.querySelectorAll('button')].find(b => b.textContent === t('profile.previewShare'))
      expect(share).toBeDefined()
      act(() => share!.click())
      const recap = document.querySelector<HTMLTextAreaElement>('[role="dialog"] textarea')!
      expect(recap.value).toContain('2025')
      expect(recap.value).toContain('13')
      expect(recap.value).not.toContain('2026')
      expect(recap.value).not.toContain('Hanoi journal')
      expect(recap.readOnly).toBe(true)
    } finally { act(() => root.unmount()); host.remove() }
  })
})
