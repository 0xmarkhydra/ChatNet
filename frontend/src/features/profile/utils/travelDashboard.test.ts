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
