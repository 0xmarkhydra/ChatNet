// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterAll, expect, it, vi } from 'vitest'
import { UiLocaleContext, createUiTranslator } from '@/shared/i18n/locale'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import type { TravelPrivateState } from '../hooks/useTravelPrivate'
import JourneyDashboard from './JourneyDashboard'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
afterAll(() => vi.unstubAllGlobals())

const trip = { id: 't1', title: 'Da Lat weekend', destination: 'Da Lat', startDate: '2099-01-01', endDate: '2099-01-03', shared: false, current: false, lookingForCompanion: false }
const passport = {
  data: null, busy: false, error: false, retry() {},
  catalog: { provinces: [{ code: '48', name: 'Da Nang' }] },
} as unknown as TravelPassportState
const privateData = { wishes: ['48', 'JP'], loading: false, error: false, retry() {} } as unknown as TravelPrivateState

it('lists marked wishes and opens the featured trip on the chosen day', async () => {
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const openTrip = vi.fn()
  const request = vi.fn(async () => Response.json({ stages: [{ id: 's1', day: '2099-01-02', note: 'Lake walk', placeId: null, postId: null }], nextCursor: null }))
  const tripPages = { trips: [trip], cursor: null, busy: false, error: false, retry() {}, more: async () => {} }
  try {
    await act(async () => root.render(<UiLocaleContext.Provider value={{ locale: 'en' }}>
      <JourneyDashboard request={request} username="dash-test" sessionKey="s" passport={passport} privateData={privateData}
        tripPages={tripPages} placesCount={0} coverFor={() => undefined} memoryAction={null} journal={null} go={vi.fn()} openTrip={openTrip} />
    </UiLocaleContext.Provider>))
    expect(host.textContent).toContain('Da Nang')
    expect(host.textContent).toContain('Japan')
    const buttons = [...host.querySelectorAll('button')]
    act(() => buttons.find(button => button.textContent?.includes('Lake walk'))!.click())
    expect(openTrip).toHaveBeenLastCalledWith('t1', '2099-01-02')
    act(() => buttons.find(button => button.textContent === createUiTranslator('en')('profile.tripOpen'))!.click())
    expect(openTrip).toHaveBeenLastCalledWith('t1', undefined)
  } finally { await act(async () => root.unmount()); host.remove() }
})
