// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterAll, afterEach, beforeEach, expect, it, vi } from 'vitest'
import { UiLocaleContext, createUiTranslator } from '@/shared/i18n/locale'
import type { Post } from '../../feed'
import type { TravelPassport, TravelTrip } from '../api/travelPassport'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import { useProfileJourney } from '../hooks/useProfileJourney'
import { postAtDestination, tripProgress } from '../utils/journeyStops'
import ProfileJourneyLine, { ProfileJourneyFilter } from './ProfileJourneyLine'
import ProfilePlacePhotos, { placePhotoStops } from './ProfilePlacePhotos'
import ProfileTravelStats from './ProfileTravelStats'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
afterAll(() => vi.unstubAllGlobals())
const trip = (id: string, destination: string, startDate: string, endDate: string, extra: Partial<TravelTrip> = {}): TravelTrip =>
  ({ id, title: 'Trip ' + id, destination, startDate, endDate, shared: true, current: false, lookingForCompanion: false, ...extra })
const hue = trip('hue', 'Huế', '2026-03-01', '2026-03-04')
const danang = trip('danang', 'Đà Nẵng, Việt Nam', '2026-12-22', '2026-12-26', { current: true, lookingForCompanion: true })
const secret = trip('secret', 'Sa Pa', '2026-05-01', '2026-05-02', { shared: false })
const post = (id: number, content: string): Post => ({ id, author: 'a', content, likes: 0, liked: false, comments: [], createdAt: '' })
const posts = [post(1, '📍 Cầu Rồng, Đà Nẵng\nhi'), post(2, '🧳 Huế 4 ngày · Huế · 2026-03-01–2026-03-04\nhi'), post(3, 'Đà Nẵng trong lời kể')]
const passport = (data: Partial<TravelPassport> = {}): TravelPassportState => ({
  busy: false, error: false, catalog: null, retry() {},
  data: { isOwner: true, visibility: 'details', geographyStatus: 'ready', catalogVersion: 'v1', provincesVisited: 14, provincesTotal: 34, countriesCount: 1, tripsCount: 2, tripsThisMonth: 0, provinces: [], countries: [], trips: [hue, danang], currentTrip: danang, badges: [], ...data },
})

let host: HTMLDivElement
let root: ReturnType<typeof createRoot>
beforeEach(() => { host = document.createElement('div'); document.body.append(host); root = createRoot(host) })
afterEach(() => { act(() => root.unmount()); host.remove() })

const ask = vi.fn(), select = vi.fn()
function Harness({ owner, state, request }: { owner: boolean; state: TravelPassportState; request: (path: string) => Promise<Response> }) {
  const journey = useProfileJourney({ request, username: 'a', sessionKey: 's', owner, passport: state, posts })
  const shown = posts.filter(journey.keep ?? (() => true))
  return <><ProfileJourneyLine owner={owner} journey={journey} onOpenTravel={() => {}} onSelect={select} onAskJoin={owner ? undefined : ask} />
    <ProfileJourneyFilter journey={journey} empty={!shown.length} /><output>{shown.map(item => item.id).join()}</output></>
}
const page = (trips: TravelTrip[], nextCursor: string | null = null) => vi.fn(async () => Response.json({ trips, nextCursor }))
const render = (props: Parameters<typeof Harness>[0], locale = 'en') =>
  act(async () => root.render(<UiLocaleContext.Provider value={{ locale }}><Harness {...props} /></UiLocaleContext.Provider>))
const button = (label: string) => [...host.querySelectorAll('button')].find(item => item.textContent?.includes(label))

it('ends at the newest stop and the next trip, filters posts by the chosen stop and restores them', async () => {
  const t = createUiTranslator('en')
  await render({ owner: true, state: passport(), request: page([hue, danang]) })
  expect([...host.querySelectorAll('li button')].map(item => item.getAttribute('title'))).toEqual(['Trip hue', 'Trip danang', null])
  await act(async () => button('Đà Nẵng, Việt Nam')!.click())
  expect(select).toHaveBeenCalled()
  expect(host.querySelector('output')?.textContent).toBe('1')
  expect(host.querySelector('[role=status]')?.textContent).toContain(t('profile.journeyFilter', { place: danang.destination }))
  await act(async () => button(t('common.seeAll'))!.click())
  expect(host.querySelector('output')?.textContent).toBe('1,2,3')
})

it('hides unshared trips from visitors and offers to message only for open trips', async () => {
  const t = createUiTranslator('en')
  await render({ owner: false, state: passport({ isOwner: false }), request: page([hue, secret, danang]) })
  expect(host.textContent).not.toContain('Sa Pa')
  await act(async () => button(t('profile.journeyAskJoin'))!.click())
  expect(ask).toHaveBeenCalledOnce()
  await render({ owner: false, state: passport({ isOwner: false, currentTrip: { ...danang, lookingForCompanion: false } }), request: page([]) })
  expect(button(t('profile.journeyAskJoin'))).toBeUndefined()
})

it('invites an owner without trips to plan the next one', async () => {
  const t = createUiTranslator('en')
  await render({ owner: true, state: passport({ trips: [], currentTrip: null, tripsCount: 0 }), request: page([]) })
  expect(button(t('profile.journeyNext'))).toBeDefined()
  await render({ owner: false, state: passport({ isOwner: false, trips: [], currentTrip: null }), request: page([]) })
  expect(host.querySelector('[data-slot=profile-journey]')).toBeNull()
})

it('groups loaded photos by destination and hides partial counts', async () => {
  const t = createUiTranslator('en')
  const stop = (value: TravelTrip, urls: string[]) => ({ trip: value, planned: false, current: false, photo: urls[0],
    photos: urls.map(url => ({ kind: 'image' as const, storageRef: url, url, name: url, sizeBytes: 1, contentType: 'image/jpeg' })) })
  const stops = [stop(danang, ['/a.jpg', '/b.jpg']), stop({ ...danang, id: 'older' }, ['/a.jpg']), stop(hue, [])]
  const show = (complete: boolean) => act(async () => root.render(<UiLocaleContext.Provider value={{ locale: 'en' }}><ProfilePlacePhotos stops={stops} complete={complete} onSelect={select} onShowAll={() => {}} /></UiLocaleContext.Provider>))
  await show(true)
  expect(host.querySelectorAll('img')).toHaveLength(1)
  expect(host.textContent).toContain(t('profile.journeyPhotoCount', { count: 2 }))
  await act(async () => button('Đà Nẵng')!.click())
  expect(select).toHaveBeenLastCalledWith('danang')
  await show(false)
  expect(host.textContent).not.toContain(t('profile.journeyPhotoCount', { count: 2 }))
})

it('keeps the newest visit first when a place was visited twice', () => {
  const stop = (value: TravelTrip) => ({ trip: value, planned: false, current: false, photos: [{ kind: 'image' as const, storageRef: value.id, name: '', sizeBytes: 1, contentType: 'image/jpeg' }] })
  expect(placePhotoStops([stop(hue), stop(danang), stop({ ...hue, id: 'old' })]).map(item => item.trip.id)).toEqual(['hue', 'danang'])
})

it('requests nothing for visitors without detail access', async () => {
  const request = page([hue])
  await render({ owner: false, state: passport({ isOwner: false, visibility: 'counts', trips: null, currentTrip: null }), request })
  expect(request).not.toHaveBeenCalled()
  expect(host.querySelector('[data-slot=profile-journey]')).toBeNull()
})

it('loads every page of trips and falls back to the passport trips when loading fails', async () => {
  const request = vi.fn(async (path: string) => Response.json(path.includes('next') ? { trips: [hue], nextCursor: null } : { trips: [secret], nextCursor: 'next' }))
  await render({ owner: true, state: passport({ trips: [danang] }), request })
  await vi.waitFor(() => expect(host.querySelectorAll('li')).toHaveLength(4))
  expect(request).toHaveBeenCalledTimes(2)
  act(() => root.unmount())
  root = createRoot(host)
  await render({ owner: true, state: passport(), request: vi.fn(async () => new Response('', { status: 503 })) })
  expect(host.querySelectorAll('li')).toHaveLength(3)
})

it('localizes the header and leaves unavailable counts out', async () => {
  for (const locale of ['vi', 'en', 'zh', 'ja', 'ko']) {
    const t = createUiTranslator(locale)
    await render({ owner: false, state: passport({ isOwner: false }), request: page([hue, danang]) }, locale)
    expect(host.textContent).toContain(t('profile.journeyAskJoin'))
    await act(async () => root.render(<UiLocaleContext.Provider value={{ locale }}><ProfileTravelStats passport={passport({ countriesCount: null }).data} friendCount={3} /></UiLocaleContext.Provider>))
    expect([...host.querySelectorAll('li')].map(item => item.textContent)).toEqual([
      '3 ' + t('profile.statFriends', { count: 3 }), '2 ' + t('profile.statTrips', { count: 2 }), '14/34 ' + t('profile.statProvinces', { count: 14 })])
  }
})

it('counts trip days on the local calendar and rejects blank destinations', () => {
  expect(tripProgress(danang, new Date(2026, 11, 23, 1))).toEqual({ day: 2, total: 5 })
  expect(tripProgress(danang, new Date(2026, 11, 26, 23, 59))).toEqual({ day: 5, total: 5 })
  expect(tripProgress(danang, new Date(2026, 11, 27))).toBeNull()
  expect(tripProgress({ startDate: 'x', endDate: 'y' })).toBeNull()
  expect(postAtDestination(posts[0], ' ')).toBe(false)
  expect(postAtDestination(post(4, '📍 Nhà cho thuê Quận 1'), 'Huế')).toBe(false)
  expect(postAtDestination(post(5, '📍 京都市'), '京都')).toBe(true)
})
