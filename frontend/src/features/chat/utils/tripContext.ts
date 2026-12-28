/** What a direct chat should know about the other person's travels (chat details column). */
import type { TravelSnapshot, TripSnapshot } from '../../../shared/api/travelSnapshot'

export type TripContext =
  | { kind: 'current'; trip: TripSnapshot; day: number; totalDays: number; together: boolean }
  | { kind: 'upcoming'; trip: TripSnapshot; daysUntil: number }
  | { kind: 'none' }

const DAY = 86_400_000

/** Days since 1970 for a YYYY-MM-DD date, or null when it is not one. */
function dayNumber(value: string): number | null {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value)
  if (!match) return null
  const time = Date.UTC(Number(match[1]), Number(match[2]) - 1, Number(match[3]))
  return Number.isNaN(time) ? null : Math.round(time / DAY)
}

const localDay = (date: Date) => Math.round(Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()) / DAY)
const sameDestination = (a: string, b: string) =>
  a.trim().localeCompare(b.trim(), undefined, { sensitivity: 'base' }) === 0

export function tripContext(theirs: TravelSnapshot | null, mine: TravelSnapshot | null, now: Date = new Date()): TripContext {
  if (!theirs) return { kind: 'none' }
  const today = localDay(now)
  const current = theirs.currentTrip
  if (current) {
    const start = dayNumber(current.startDate)
    const end = dayNumber(current.endDate)
    if (start !== null && end !== null && end >= start) {
      const totalDays = end - start + 1
      const day = Math.min(Math.max(today - start + 1, 1), totalDays)
      const together = Boolean(mine?.currentTrip && sameDestination(mine.currentTrip.destination, current.destination))
      return { kind: 'current', trip: current, day, totalDays, together }
    }
  }
  const upcoming = (theirs.trips ?? [])
    .map(trip => ({ trip, start: dayNumber(trip.startDate) }))
    .filter((item): item is { trip: TripSnapshot; start: number } => item.start !== null && item.start > today)
    .sort((a, b) => a.start - b.start)[0]
  if (upcoming) return { kind: 'upcoming', trip: upcoming.trip, daysUntil: upcoming.start - today }
  return { kind: 'none' }
}
