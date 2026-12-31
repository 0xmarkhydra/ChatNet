import type { TravelTrip } from '../api/travelPassport'

/** The trip marked current or happening today first, then the nearest upcoming one, then the most recently ended. */
export function featuredTrip(trips: TravelTrip[], today: string) {
  const active = trips.find(t => t.current && t.endDate >= today)
    ?? trips.find(t => t.startDate <= today && t.endDate >= today)
  if (active) return active

  let upcoming: TravelTrip | undefined
  let latest: TravelTrip | undefined
  for (const trip of trips) {
    if (trip.startDate > today) {
      if (!upcoming || trip.startDate.localeCompare(upcoming.startDate) < 0) upcoming = trip
    } else if (!latest || trip.endDate.localeCompare(latest.endDate) > 0) latest = trip
  }
  return upcoming ?? latest
}

export function daysUntil(date: string, today: string) {
  return Math.round((Date.parse(date.slice(0, 10)) - Date.parse(today)) / 86_400_000)
}

/** The locked badge closest to being earned; the last badge once all are earned. */
export function nextBadge<T extends string>(codes: T[], earned: string[], ratio: (code: T) => number) {
  return codes.filter(code => !earned.includes(code)).sort((a, b) => ratio(b) - ratio(a))[0] ?? codes[codes.length - 1]
}
