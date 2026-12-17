// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterAll, describe, expect, it, vi } from 'vitest'
import { createUiTranslator, UiLocaleContext } from '@/shared/i18n/locale'
import JourneyNotes from './JourneyNotes'
import JourneyHighlights from './JourneyHighlights'
import type { TravelPassportState } from '../hooks/useTravelPassport'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
afterAll(() => vi.unstubAllGlobals())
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
      const select = host.querySelector('select')!
      act(() => { select.value = '2025'; select.dispatchEvent(new Event('change', { bubbles: true })) })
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
