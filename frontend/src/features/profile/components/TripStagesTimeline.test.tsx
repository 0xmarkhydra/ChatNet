// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { MemoryRouter } from 'react-router-dom'
import { afterAll, describe, expect, it, vi } from 'vitest'
import { createUiTranslator, UiLocaleContext } from '@/shared/i18n/locale'
import type { TravelTrip } from '../api/travelPassport'
import { TripStages } from './TripItinerary'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
afterAll(() => vi.unstubAllGlobals())
const trip: TravelTrip = { id: 'timeline-test', title: 'Hội An', destination: 'Hội An', startDate: '2026-12-01', endDate: '2026-12-05', current: false, shared: false, lookingForCompanion: false }
const stages = [
  { id: 'later', day: '2026-12-03', note: 'Later stop', placeId: null, postId: null },
  { id: 'first', day: '2026-12-01', note: 'First stop', placeId: null, postId: null },
  { id: 'second', day: '2026-12-03', note: 'Another stop', placeId: null, postId: null },
]

describe('trip stage timeline', () => {
  it.each(['vi', 'en', 'zh', 'ja', 'ko'])('groups real dates, filters stages and keeps editing available in %s', async locale => {
    const t = createUiTranslator(locale)
    const host = document.createElement('div')
    document.body.append(host)
    const root = createRoot(host)
    const request = vi.fn(async (path: string) => {
      if (path.endsWith('/stages')) return Response.json({ stages, nextCursor: null })
      return Response.json([])
    })
    try {
      await act(async () => root.render(<MemoryRouter><UiLocaleContext.Provider value={{ locale }}>
        <TripStages request={request} trip={trip} username="timeline-test" />
      </UiLocaleContext.Provider></MemoryRouter>))
      const articles = () => [...host.querySelectorAll('article')].map(v => v.textContent)
      expect(articles()).toHaveLength(1)
      expect(articles()[0]).toContain('First stop')
      const nav = host.querySelector('nav')!
      const buttons = [...nav.querySelectorAll('button')]
      expect(buttons).toHaveLength(5)
      act(() => buttons[2].click())
      expect(articles()).toHaveLength(2)
      expect(host.textContent).not.toContain('First stop')
      expect(host.textContent).toContain('Later stop')
      expect(host.textContent).toContain('Another stop')
      expect(buttons[2].getAttribute('aria-pressed')).toBe('true')
      expect(host.querySelector(`button[aria-label="${t('profile.tripEditStop')}"]`)).not.toBeNull()
      expect(host.textContent).not.toContain(t('profile.tripSuggest'))
      expect(request).toHaveBeenCalledTimes(1)
    } finally {
      await act(async () => root.unmount())
      host.remove()
    }
  })

  it('fills an empty trip with suggested stops', async () => {
    const t = createUiTranslator('vi')
    const host = document.createElement('div')
    const root = createRoot(host)
    const written: Array<{ day: string; startsAt: string; name: string }> = []
    const request = vi.fn(async (path: string, init?: RequestInit) => {
      if (init?.method === 'PUT') written.push(JSON.parse(String(init.body)))
      return Response.json(path.endsWith('/stages') ? { stages: [], nextCursor: null } : {})
    })
    try {
      await act(async () => root.render(<MemoryRouter><UiLocaleContext.Provider value={{ locale: 'vi' }}>
        <TripStages request={request} trip={{ ...trip, id: 'suggest', destination: 'Ninh Bình, Việt Nam', endDate: '2026-12-02' }} username="suggest-test" />
      </UiLocaleContext.Provider></MemoryRouter>))
      const button = [...host.querySelectorAll('button')].find(v => v.textContent === t('profile.tripSuggest'))!
      await act(async () => button.click())
      expect(written.map(v => [v.day, v.startsAt])).toEqual([['2026-12-01', '09:00'], ['2026-12-01', '14:00'], ['2026-12-02', '09:00']])
      expect(written[0].name).toBe(t('profile.tripTodo37').split('|')[0])
    } finally {
      await act(async () => root.unmount())
    }
  })
})
