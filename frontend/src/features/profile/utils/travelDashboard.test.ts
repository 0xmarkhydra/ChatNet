import { expect, it } from 'vitest'
import { daysUntil, featuredTrip, nextBadge } from './travelDashboard'

const trip = (id: string, startDate: string, endDate = startDate) =>
  ({ id, title: id, destination: id, startDate, endDate, shared: false, current: false, lookingForCompanion: false })

it('features the ongoing trip, then the nearest upcoming, then the latest ended', () => {
  const past = trip('past', '2026-01-01'), older = trip('older', '2025-01-01'), soon = trip('soon', '2027-01-02'), later = trip('later', '2027-05-01')
  expect(featuredTrip([later, past, trip('now', '2026-12-23', '2026-12-25'), soon], '2026-12-24')?.id).toBe('now')
  expect(featuredTrip([later, past, soon], '2026-12-24')?.id).toBe('soon')
  expect(featuredTrip([soon, { ...later, current: true }], '2026-12-24')?.id).toBe('later')
  expect(featuredTrip([older, past], '2026-12-24')?.id).toBe('past')
  expect(featuredTrip([], '2026-12-24')).toBeUndefined()
  expect(daysUntil('2027-01-02', '2026-12-24')).toBe(9)
})
it('picks the locked badge with the most progress', () => {
  const codes = ['a', 'b', 'c']
  const ratio = (code: string) => ({ a: 0.1, b: 0.6, c: 0.3 })[code]!
  expect(nextBadge(codes, [], ratio)).toBe('b')
  expect(nextBadge(codes, ['b'], ratio)).toBe('c')
  expect(nextBadge(codes, codes, ratio)).toBe('c')
})

it('preserves marked-current priority and input order for overlapping trips', () => {
  const today = '2026-12-24'
  const active = trip('active', today, '2026-12-26')
  const expiredCurrent = { ...trip('expired', '2026-12-20'), current: true }
  const firstCurrent = { ...trip('current-one', '2026-12-25'), current: true }
  const secondCurrent = { ...trip('current-two', today), current: true }
  expect(featuredTrip([active, expiredCurrent, firstCurrent, secondCurrent], today)).toBe(firstCurrent)
  expect(featuredTrip([expiredCurrent, active, trip('overlap', today)], today)).toBe(active)
})

it('keeps the first trip on equal start or end dates without sorting the source', () => {
  const today = '2026-12-24'
  const futureFirst = trip('future-first', '2027-01-01')
  const futureSecond = trip('future-second', '2027-01-01')
  const pastFirst = trip('past-first', '2026-11-01', '2026-12-01')
  const pastSecond = trip('past-second', '2026-11-20', '2026-12-01')
  const future = [futureSecond, pastFirst, futureFirst]
  const past = [pastSecond, pastFirst]
  Object.freeze(future)
  Object.freeze(past)
  expect(featuredTrip(future, today)).toBe(futureSecond)
  expect(featuredTrip(past, today)).toBe(pastSecond)
})

it('matches the stable legacy selection across large and mixed snapshots', () => {
  const today = '2026-12-24'
  const snapshots = [0, 1, 20, 200, 1000].flatMap(size =>
    ['past', 'future', 'mixed'].map(mode => Array.from({ length: size }, (_, i) => {
      const future = mode === 'future' || (mode === 'mixed' && i % 2 === 0)
      const day = String((i * 17) % 23 + 1).padStart(2, '0')
      return Object.freeze(trip(String(i), (future ? '2027-01-' : '2026-12-') + day))
    })),
  )
  for (const trips of snapshots) {
    const expected = trips.find(t => t.current && t.endDate >= today)
      ?? trips.find(t => t.startDate <= today && t.endDate >= today)
      ?? trips.filter(t => t.startDate > today).sort((a, b) => a.startDate.localeCompare(b.startDate))[0]
      ?? [...trips].sort((a, b) => b.endDate.localeCompare(a.endDate))[0]
    Object.freeze(trips)
    expect(featuredTrip(trips, today)).toBe(expected)
  }
})
