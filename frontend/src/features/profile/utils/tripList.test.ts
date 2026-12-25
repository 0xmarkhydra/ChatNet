import { expect, it } from 'vitest'
import { sortTrips } from './tripList'

const trip = (id: string, startDate: string, endDate: string) =>
  ({ id, title: id, destination: id, startDate, endDate, shared: false, current: false, lookingForCompanion: false })
const trips = [trip('a', '2025-03-01', '2025-03-09'), trip('b', '2026-05-01', '2026-05-02'), trip('c', '2026-01-01', '2026-01-04')]

it('sorts and filters trips by year', () => {
  const ids = (sort: 'new' | 'old' | 'long', year = '') => sortTrips(trips, sort, year).map(t => t.id).join('')
  expect(ids('new')).toBe('bca')
  expect(ids('old')).toBe('acb')
  expect(ids('long')).toBe('acb')
  expect(ids('new', '2026')).toBe('bc')
  expect(trips[0].id).toBe('a')
})
