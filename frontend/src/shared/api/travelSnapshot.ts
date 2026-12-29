/** A read-only view of someone's trips, for places outside the profile (e.g. the chat details column).
 * Reads the same passport endpoint as the profile. Another person's trips count only when their
 * passport shows details and the trip itself is shared; anything else comes back as null. */

export type TripSnapshot = {
  id: string; title: string; destination: string; startDate: string; endDate: string; current: boolean
}
export type TravelSnapshot = { currentTrip: TripSnapshot | null; trips: TripSnapshot[] | null }

type Request = (path: string, init?: RequestInit) => Promise<Response>

const isRecord = (value: unknown): value is Record<string, unknown> =>
  typeof value === 'object' && value !== null && !Array.isArray(value)

function trip(value: unknown, owner: boolean): TripSnapshot | null {
  if (!isRecord(value)) return null
  const fields = ['id', 'title', 'destination', 'startDate', 'endDate'] as const
  if (!fields.every(key => typeof value[key] === 'string')) return null
  if (!owner && value.shared !== true) return null
  return {
    id: value.id as string, title: value.title as string, destination: value.destination as string,
    startDate: value.startDate as string, endDate: value.endDate as string, current: value.current === true,
  }
}

export function parseTravelSnapshot(raw: unknown): TravelSnapshot | null {
  if (!isRecord(raw)) return null
  const owner = raw.isOwner === true
  if (!owner && raw.visibility !== 'details') return null
  const trips = Array.isArray(raw.trips)
    ? raw.trips.map(item => trip(item, owner)).filter((item): item is TripSnapshot => item !== null)
    : null
  return { currentTrip: trip(raw.currentTrip, owner), trips }
}

export async function readTravelSnapshot(request: Request, username: string, signal: AbortSignal): Promise<TravelSnapshot | null> {
  const response = await request('/api/feed/travel/passports/' + encodeURIComponent(username), { cache: 'no-store', signal })
  if (!response.ok) return null
  return parseTravelSnapshot(await response.json().catch(() => null))
}
