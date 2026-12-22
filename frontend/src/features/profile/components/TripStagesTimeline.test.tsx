// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { MemoryRouter } from 'react-router-dom'
import { afterAll, describe, expect, it, vi } from 'vitest'
import { createUiTranslator, UiLocaleContext } from '@/shared/i18n/locale'
import type { TravelTrip } from '../api/travelPassport'
import { TripStages } from './TravelResources'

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
      expect(articles()).toHaveLength(3)
      expect(articles()[0]).toContain('First stop')
      const nav = host.querySelector('nav')!
      const buttons = [...nav.querySelectorAll('button')]
      expect(buttons).toHaveLength(6)
      act(() => buttons[3].click())
      expect(articles()).toHaveLength(2)
      expect(host.textContent).not.toContain('First stop')
      expect(host.textContent).toContain('Later stop')
      expect(host.textContent).toContain('Another stop')
      expect(buttons[3].getAttribute('aria-pressed')).toBe('true')
      act(() => buttons[0].click())
      expect(articles()).toHaveLength(3)
      expect(host.textContent).toContain(t('common.edit'))
      expect(request).toHaveBeenCalledTimes(1)
    } finally {
      await act(async () => root.unmount())
      host.remove()
    }
  })
})
