import type { TravelTrip } from '../api/travelPassport'

export type TripSort = 'new' | 'old' | 'long'
export const TRIPS_PER_PAGE = 5

const length = (trip: TravelTrip) => Date.parse(trip.endDate) - Date.parse(trip.startDate)

export function sortTrips(trips: TravelTrip[], sort: TripSort, year: string) {
  const filtered = trips.filter(trip => !year || trip.startDate.startsWith(year))
  if (filtered.length < 2) return filtered
  // A two-trip sort only compares once; longer lists reuse each parsed duration.
  if (sort === 'long' && filtered.length > 2) {
    return filtered.map(trip => ({ trip, duration: length(trip) }))
      .sort((a, b) => b.duration - a.duration || b.trip.startDate.localeCompare(a.trip.startDate))
      .map(({ trip }) => trip)
  }
  return filtered.sort((a, b) =>
    sort === 'long' ? length(b) - length(a) || b.startDate.localeCompare(a.startDate)
      : sort === 'old' ? a.startDate.localeCompare(b.startDate) : b.startDate.localeCompare(a.startDate))
}
