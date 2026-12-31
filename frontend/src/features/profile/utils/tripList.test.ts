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

it('keeps equal duration and date ties stable without mutating the source', () => {
  const older = trip('older', '2026-01-01', '2026-01-03')
  const first = trip('first', '2026-02-01', '2026-02-03')
  const second = trip('second', '2026-02-01', '2026-02-03')
  const longest = trip('longest', '2025-01-01', '2025-01-10')
  const input = [older, first, second, longest]
  input.forEach(Object.freeze)
  Object.freeze(input)
  const result = sortTrips(input, 'long', '')
  expect(result).toEqual([longest, first, second, older])
  expect(result[1]).toBe(first)
  expect(result[2]).toBe(second)
  expect(input).toEqual([older, first, second, longest])
})

it('uses the newest-start fallback if the duration cannot be parsed', () => {
  const invalid = trip('invalid', '2026-03-01', 'not-a-date')
  const a = trip('a', '2026-01-01', '2026-01-03')
  const b = trip('b', '2026-02-01', '2026-02-03')
  expect(sortTrips([a, invalid, b], 'long', '')).toEqual([invalid, b, a])
})

it('filters before sorting and keeps the two-trip duration order', () => {
  const longer = trip('longer', '2026-01-01', '2026-01-10')
  const shorter = trip('shorter', '2026-12-01', '2026-12-02')
  const excluded = trip('excluded', '2025-01-01', '2025-12-31')
  expect(sortTrips([shorter, excluded, longer], 'long', '2026')).toEqual([longer, shorter])
  expect(sortTrips([shorter, excluded, longer], 'long', '2024')).toEqual([])
})

it('returns independent arrays for empty and singleton results', () => {
  const input = [trips[0]]
  for (const sort of ['new', 'old', 'long'] as const) {
    const result = sortTrips(input, sort, '')
    expect(result).not.toBe(input)
    expect(result[0]).toBe(input[0])
    expect(sortTrips([], sort, '')).toEqual([])
  }
})

it('preserves every original trip and sorts large lists by duration', () => {
  const input = Array.from({ length: 1000 }, (_, i) =>
    trip(String(i), '2026-01-01', `2026-01-${String(1 + i % 28).padStart(2, '0')}`))
  const expected = [...input].sort((a, b) => b.endDate.localeCompare(a.endDate))
  const actual = sortTrips(input, 'long', '2026')
  expect(actual).toEqual(expected)
  actual.forEach((row, index) => expect(row).toBe(expected[index]))
  expect(input[0].id).toBe('0')
  expect(input[999].id).toBe('999')
})
