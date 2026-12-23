import { parsePostExtras, type Post } from '../../feed'
import type { TravelTrip } from '../api/travelPassport'
import { matches } from './travelEntries'

const DAY = 86_400_000

/** Day of the trip in the viewer's calendar; null outside the trip dates or when they are invalid. */
export function tripProgress(trip: Pick<TravelTrip, 'startDate' | 'endDate'>, now = new Date()) {
  const start = Date.parse(trip.startDate + 'T00:00:00Z')
  const today = Date.UTC(now.getFullYear(), now.getMonth(), now.getDate())
  const day = Math.round((today - start) / DAY) + 1
  const total = Math.round((Date.parse(trip.endDate + 'T00:00:00Z') - start) / DAY) + 1
  return day >= 1 && day <= total ? { day, total } : null
}

export function isPlannedTrip(trip: Pick<TravelTrip, 'startDate'>, now = new Date()) {
  return Date.parse(trip.startDate + 'T00:00:00Z') > Date.UTC(now.getFullYear(), now.getMonth(), now.getDate())
}

// Whole words only: "Huế" must not match "cho thuê". Scripts without spaces keep substring matching.
function mentions(text: string, place: string) {
  if (!/\p{Script=Latin}/u.test(place)) return matches(text, place)
  // matches() trims spaces, so "|" marks the word edges.
  const words = (value: string) => ('|' + value + '|').replace(/[^\p{L}\p{N}\p{M}]+/gu, '|')
  return matches(words(text), words(place))
}

/** A post belongs to a stop through its check-in place or attached trip; posts carry no trip ID. */
export function postAtDestination(post: Post, destination: string) {
  const place = destination.split(',')[0].trim()
  if (!place || !post.content) return false
  const { location, trip } = parsePostExtras(post.content)
  return mentions(location, place) || mentions(trip, place)
}
