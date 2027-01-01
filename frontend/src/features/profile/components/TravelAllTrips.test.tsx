// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterAll, beforeEach, expect, it, vi } from 'vitest'
import { UiLocaleContext, createUiTranslator } from '@/shared/i18n/locale'
import type { TravelTrip } from '../api/travelPassport'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import { useTravelTripPages } from '../hooks/useTravelTripPages'
import { sortTrips } from '../utils/tripList'
import { featuredTrip } from '../utils/travelDashboard'
import TravelAllTrips from './TravelAllTrips'

vi.mock('../hooks/useTravelTripPages')
vi.mock('../utils/tripList', async importOriginal => {
  const actual = await importOriginal<typeof import('../utils/tripList')>()
  return { ...actual, sortTrips: vi.fn(actual.sortTrips) }
})
vi.mock('../utils/travelDashboard', async importOriginal => {
  const actual = await importOriginal<typeof import('../utils/travelDashboard')>()
  return { ...actual, featuredTrip: vi.fn(actual.featuredTrip) }
})
vi.mock('./ProfileTravelManager', () => ({ default: () => null }))
vi.mock('./TripInvitations', () => ({ TripInvitations: () => null }))
vi.mock('./TripDetail', () => ({
  default: ({ trip, onBack }: { trip: TravelTrip; onBack: () => void }) => (
    <section><h3>{trip.title}</h3><button onClick={onBack}>Back from detail</button></section>
  ),
}))

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
afterAll(() => vi.unstubAllGlobals())
beforeEach(() => vi.clearAllMocks())

const trip = (id: string, startDate: string, endDate = startDate): TravelTrip => ({
  id, title: id, destination: 'Hanoi', startDate, endDate,
  shared: false, current: false, lookingForCompanion: false,
})
const passport: TravelPassportState = {
  busy: false, error: false, catalog: null, retry: vi.fn(),
  data: {
    visibility: 'private', isOwner: false, geographyStatus: 'hidden', catalogVersion: 'v1',
    provincesVisited: null, provincesTotal: null, countriesCount: null, tripsCount: null,
    tripsThisMonth: null, provinces: null, countries: null, trips: null, currentTrip: null, badges: null,
  },
}
const t = createUiTranslator('en')
const pageState = (trips: TravelTrip[]) => ({
  trips, cursor: null, busy: false, error: false, retry: vi.fn(), more: vi.fn(async () => {}),
})
const oldTrips = () => [
  ...Array.from({ length: 8 }, (_, i) => trip('Past ' + (i + 1), '2020-01-0' + (i + 1))),
  trip('Longer', '2019-01-01', '2019-01-09'),
]

function fixture() {
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const request = vi.fn(async () => Response.json({ stages: [], nextCursor: null }))
  const render = (value = passport, account = 'alice') => act(async () => root.render(
    <UiLocaleContext.Provider value={{ locale: 'en' }}>
      <TravelAllTrips key={account} username={account} sessionKey={account} request={request} passport={value} />
    </UiLocaleContext.Provider>,
  ))
  const click = (label: string) => act(async () => {
    const button = [...host.querySelectorAll('button')].find(el =>
      el.getAttribute('aria-label') === label || el.textContent === label)
    expect(button).toBeDefined()
    button!.click()
  })
  const rowTitles = () => [...host.querySelectorAll('h4 button')].map(el => el.textContent)
  const changeSort = (sort: string) => act(async () => {
    const select = host.querySelector('select')!
    select.value = sort
    select.dispatchEvent(new Event('change', { bubbles: true }))
  })
  const close = async () => { await act(async () => root.unmount()); host.remove() }
  return { host, render, click, rowTitles, changeSort, close }
}

it('reuses classification and sort across pagination, detail and unchanged parent snapshots', async () => {
  const state = pageState(oldTrips())
  vi.mocked(useTravelTripPages).mockReturnValue(state)
  const view = fixture()
  try {
    await view.render()
    expect(view.rowTitles()).toEqual(['Past 8', 'Past 7', 'Past 6', 'Past 5', 'Past 4'])
    const initialSorts = vi.mocked(sortTrips).mock.calls.length
    const initialFeatured = vi.mocked(featuredTrip).mock.calls.length
    await view.click(t('profile.tripPageNext'))
    expect(view.rowTitles()).toEqual(['Past 3', 'Past 2', 'Past 1', 'Longer'])
    await view.click(t('profile.previewDetails') + ' Past 2')
    expect(view.host.textContent).toContain('Back from detail')
    await view.click('Back from detail')
    expect(state.retry).toHaveBeenCalledTimes(1)
    expect(view.rowTitles()).toEqual(['Past 3', 'Past 2', 'Past 1', 'Longer'])
    for (let i = 0; i < 20; i++) await view.render({ ...passport })
    expect(sortTrips).toHaveBeenCalledTimes(initialSorts)
    expect(featuredTrip).toHaveBeenCalledTimes(initialFeatured)
    await view.changeSort('long')
    expect(view.rowTitles()[0]).toBe('Longer')
    expect(sortTrips).toHaveBeenCalledTimes(initialSorts + 1)
    await view.click('2020')
    expect(view.rowTitles()).not.toContain('Longer')
    expect(sortTrips).toHaveBeenCalledTimes(initialSorts + 2)
    expect(featuredTrip).toHaveBeenCalledTimes(initialFeatured)
  } finally { await view.close() }
})

it('refreshes projections for new trip snapshots including unchanged IDs and current-trip changes', async () => {
  const original = oldTrips()
  vi.mocked(useTravelTripPages).mockReturnValue(pageState(original))
  const view = fixture()
  try {
    await view.render()
    const initialSorts = vi.mocked(sortTrips).mock.calls.length
    const initialFeatured = vi.mocked(featuredTrip).mock.calls.length
    await view.click(t('profile.tripPageNext'))
    const replacement = [{ ...original[0], title: 'Updated one' }]
    vi.mocked(useTravelTripPages).mockReturnValue(pageState(replacement))
    await view.render()
    expect(view.rowTitles()).toEqual(['Updated one'])
    expect(sortTrips).toHaveBeenCalledTimes(initialSorts + 1)
    expect(featuredTrip).toHaveBeenCalledTimes(initialFeatured + 1)
    const current = trip('Current addition', '2098-01-01', '2098-01-03')
    await view.render({ ...passport, data: { ...passport.data!, currentTrip: current } })
    expect(view.host.textContent).toContain('Current addition')
    expect(view.rowTitles()).toEqual(['Updated one'])
    expect(featuredTrip).toHaveBeenCalledTimes(initialFeatured + 2)
    await view.render({ ...passport, data: { ...passport.data!, currentTrip: { ...current, title: 'New current title' } } })
    expect(view.host.textContent).toContain('New current title')
    expect(view.host.textContent).not.toContain('Current addition')
    expect(view.rowTitles()).toEqual(['Updated one'])
    const alreadyListed = { ...current, title: 'Listed current', current: true }
    vi.mocked(useTravelTripPages).mockReturnValue(pageState([...replacement, alreadyListed]))
    await view.render({ ...passport, data: { ...passport.data!, currentTrip: current } })
    expect(view.host.textContent).toContain('Listed current')
    expect(view.host.textContent).not.toContain('Current addition')
    expect(view.rowTitles()).toEqual(['Updated one'])
    const bob = trip('Bob trip', '2018-01-01')
    vi.mocked(useTravelTripPages).mockReturnValue(pageState([bob]))
    await view.render(passport, 'bob')
    expect(view.rowTitles()).toEqual(['Bob trip'])
    expect(view.host.textContent).not.toContain('Updated one')
    expect(view.host.textContent).not.toContain('Listed current')
  } finally { await view.close() }
})
