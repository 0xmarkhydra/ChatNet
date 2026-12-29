import { describe, expect, it } from 'vitest'
import type { TripSnapshot } from '../../../shared/api/travelSnapshot'
import { tripContext } from './tripContext'

const trip = (over: Partial<TripSnapshot>): TripSnapshot => ({
  id: 't', title: 'Trip', destination: 'Hội An', startDate: '2026-12-26', endDate: '2026-12-30', current: false, ...over,
})
const today = new Date(2026, 11, 28, 15, 0)

describe('tripContext', () => {
  it('counts the day of a current trip', () => {
    const current = trip({ current: true })
    expect(tripContext({ currentTrip: current, trips: [current] }, null, today))
      .toEqual({ kind: 'current', trip: current, day: 3, totalDays: 5, together: false })
  })

  it('notices when both people are in the same place', () => {
    const theirs = trip({ current: true })
    const mine = trip({ id: 'm', current: true, destination: 'hội an ' })
    expect(tripContext({ currentTrip: theirs, trips: null }, { currentTrip: mine, trips: null }, today))
      .toMatchObject({ kind: 'current', together: true })
  })

  it('falls back to the next trip that has not started', () => {
    const past = trip({ id: 'p', startDate: '2026-11-01', endDate: '2026-11-03' })
    const later = trip({ id: 'l', destination: 'Kyoto', startDate: '2027-01-10', endDate: '2027-01-15' })
    const soon = trip({ id: 's', destination: 'Đà Lạt', startDate: '2026-12-29', endDate: '2027-01-02' })
    expect(tripContext({ currentTrip: null, trips: [past, later, soon] }, null, today))
      .toEqual({ kind: 'upcoming', trip: soon, daysUntil: 1 })
  })

  it('shows nothing for a hidden passport or broken dates', () => {
    expect(tripContext(null, null, today)).toEqual({ kind: 'none' })
    expect(tripContext({ currentTrip: trip({ startDate: 'soon' }), trips: [] }, null, today)).toEqual({ kind: 'none' })
  })
})
