import type { TravelTrip } from '../api/travelPassport'

export type TripSort = 'new' | 'old' | 'long'
export const TRIPS_PER_PAGE = 5

const length = (trip: TravelTrip) => Date.parse(trip.endDate) - Date.parse(trip.startDate)

export function sortTrips(trips: TravelTrip[], sort: TripSort, year: string) {
  return trips.filter(trip => !year || trip.startDate.startsWith(year)).sort((a, b) =>
    sort === 'long' ? length(b) - length(a) || b.startDate.localeCompare(a.startDate)
      : sort === 'old' ? a.startDate.localeCompare(b.startDate) : b.startDate.localeCompare(a.startDate))
}
