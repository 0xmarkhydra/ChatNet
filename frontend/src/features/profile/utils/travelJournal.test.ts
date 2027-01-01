import { expect, it } from 'vitest'
import type { Post } from '../../feed'
import type { TravelPassport, TravelTrip } from '../api/travelPassport'
import { checkInEntries } from './travelEntries'
import { groupTravelJournal, projectTravelJournal } from './travelJournal'

const post = (id: number, date: string, place: string): Post => ({
  id, author: 'alice', visibility: 'public', content: '📍 ' + place,
  likes: 0, liked: false, comments: [], createdAt: date,
})
const trip = (id: string, startDate: string, endDate: string): TravelTrip => ({
  id, title: id, destination: 'Hanoi', startDate, endDate, shared: false, current: false, lookingForCompanion: false,
})
const data: TravelPassport = {
  isOwner: true, visibility: 'private', geographyStatus: 'ready', catalogVersion: 'v1',
  provincesVisited: null, provincesTotal: null, countriesCount: null, tripsCount: null, tripsThisMonth: null,
  provinces: [{ code: '01', firstVisitedAt: '2025-01-01' }, { code: 'invalid', firstVisitedAt: 'bad-date' }],
  countries: [{ code: 'JP', firstVisitedAt: '2025-01-01' }, { code: 'unknown', firstVisitedAt: '2024-12-31' }],
  trips: [trip('same-day', '2025-01-01', '2025-01-01'), trip('ongoing', '2025-01-02', '2026-01-02'), trip('future', '2026-01-01', '2026-01-03')],
  currentTrip: null, badges: null,
}
const catalog = { version: 'v1', provincesTotal: 1, provinces: [{ code: '01', name: 'Hanoi' }] }
const base = { data, catalog, locale: 'en', today: '2025-12-31' }

it('sorts UTC dates, keeps equal timestamps stable, and excludes invalid and future events', () => {
  const checkins = checkInEntries([
    post(1, '2025-01-01T07:00:00+07:00', 'First'),
    post(2, '2025-01-01T00:00:00Z', 'Second'),
    post(3, '2025-01-01T00:30:00+01:00', 'UTC previous year'),
    post(4, 'bad-date', 'Invalid'),
  ])
  const result = projectTravelJournal({ ...base, checkins })
  expect(result.events.map(event => event.id)).toEqual(['songoing', 'checkin:1', 'checkin:2', 'p01', 'cJP', 'ssame-day', 'esame-day', 'checkin:3', 'cunknown'])
  expect(result.events.find(event => event.id === 'cJP')?.title).toBe('Japan')
  expect(result.events.find(event => event.id === 'cunknown')?.title).toBe('unknown')
  expect(result.events.find(event => event.id === 'p01')?.title).toBe('Hanoi')
  expect(result.years).toEqual(['2025', '2024'])
  expect(result.events.find(event => event.id === 'checkin:3')?.month).toBe('2024-12')
  expect(result.byId.get('checkin:1')).toBe(checkins[0].post)
})

it('filters by year and event kind without mutating the accepted snapshot', () => {
  const first = post(1, '2025-01-01', 'Original')
  const sameId = post(1, '2024-12-31', 'Latest reference')
  const checkins = checkInEntries([first, sameId])
  checkins.forEach(Object.freeze)
  Object.freeze(checkins)
  const result = projectTravelJournal({ ...base, checkins })
  expect(result.byId.get('checkin:1')).toBe(sameId)
  expect([...groupTravelJournal(result, '2025', 'checkins').groups.values()].flat().map(e => e.title)).toEqual(['Original'])
  expect([...groupTravelJournal(result, '2024', 'places').groups.values()].flat().map(e => e.id)).toEqual(['cunknown'])
  expect([...groupTravelJournal(result, '2025', 'trips').groups.values()].flat().map(e => e.id)).toEqual(['songoing', 'ssame-day', 'esame-day'])
  expect(groupTravelJournal(result, 'missing', 'all').effectiveYear).toBe('')
  expect(result.events.filter(e => e.id === 'checkin:1').map(e => e.title)).toEqual(['Original', 'Latest reference'])
})

it('honors an explicit empty trip list and returns genuine empty projections', () => {
  const empty = projectTravelJournal({ ...base, data: null, catalog: null, checkins: [] })
  expect(empty.events).toEqual([])
  expect(empty.years).toEqual([])
  expect(groupTravelJournal(empty, '2025', 'all').groups.size).toBe(0)
  const withoutTrips = projectTravelJournal({ ...base, checkins: [], trips: [] })
  expect(groupTravelJournal(withoutTrips, '', 'trips').groups.size).toBe(0)
  expect(withoutTrips.events.map(e => e.id)).toEqual(['p01', 'cJP', 'cunknown'])
})
