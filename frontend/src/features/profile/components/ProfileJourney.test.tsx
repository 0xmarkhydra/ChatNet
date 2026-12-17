// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { it, vi, expect, afterAll } from 'vitest'
import { UiLocaleContext, createUiTranslator } from '@/shared/i18n/locale'
import ProfileJourney from './ProfileJourney'
import type { TravelPassportState } from '../hooks/useTravelPassport'
vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
afterAll(() => vi.unstubAllGlobals())
const passport: TravelPassportState = {
  busy: false,
  error: false,
  catalog: null,
  retry() {},
  data: {
    visibility: 'private',
    isOwner: false,
    geographyStatus: 'hidden',
    catalogVersion: 'v1',
    provincesVisited: null,
    provincesTotal: null,
    countriesCount: null,
    tripsCount: null,
    tripsThisMonth: null,
    provinces: null,
    countries: null,
    trips: null,
    currentTrip: null,
    badges: null,
  },
}
it('keeps a visitor journal read-only and separate from private passport details', async () => {
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const t = createUiTranslator('en')
  const request = vi.fn(async () =>
    Response.json({
      notes: [
        { id: '1', day: '2026-12-17', note: 'Private note', shared: false },
        { id: '2', day: '2026-12-15', note: 'Lake sunset', shared: true },
        { id: '3', day: '2026-12-14', note: 'River', shared: true },
      ],
      nextCursor: null,
    }),
  )
  const render = (ready: boolean) =>
    act(async () =>
      root.render(
        <UiLocaleContext.Provider value={{ locale: 'en' }}>
          <ProfileJourney
            owner={false}
            ready={ready}
            username="visitor"
            passport={passport}
            request={request}
            feed={{
              posts: [],
              busy: false,
              more: false,
              error: '',
              showMap: false,
              onRetry: vi.fn(),
              onMore: vi.fn(),
              onOpen: vi.fn(),
            }}
          />
        </UiLocaleContext.Provider>,
      ),
    )
  try {
    await render(false)
    expect(request).not.toHaveBeenCalled()
    await render(true)
    expect(host.textContent).not.toContain('Private note')
    expect(host.textContent).not.toContain(t('profile.managePassport'))
    expect(host.textContent).toContain(t('common.public'))
    const button = (label: string) =>
      [...host.querySelectorAll('button')].find((el) => el.textContent?.includes(label))!
    const arrow = (label: string, key: string) =>
      act(async () => {
        button(label).dispatchEvent(new KeyboardEvent('keydown', { key, bubbles: true }))
      })
    await arrow('Lake sunset', 'ArrowRight')
    expect(host.querySelector('article')?.textContent).toContain('River')
    await arrow('River', 'ArrowLeft')
    await act(async () => button('Lake sunset').click())
    expect(document.querySelector('[role=dialog]')?.textContent).toContain('Lake sunset')
    expect(document.body.textContent).not.toContain(t('profile.travelWrite'))
    expect(host.textContent).not.toContain('Private note')
    await act(async () => {
      document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }))
    })
    await act(async () => button(t('profile.travelPlaces')).click())
    expect(document.body.textContent).not.toContain(t('profile.travelLoadedCheckins'))
    expect(document.querySelector('[role=dialog]')?.textContent).toContain(t('profile.travelDetailsHidden'))
  } finally {
    await act(async () => root.unmount())
    host.remove()
  }
})
