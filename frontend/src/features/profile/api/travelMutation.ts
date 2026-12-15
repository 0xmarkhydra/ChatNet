import type { ProfileRequest } from './profile'
import { deleteTravelTrip, readTravelPassport, readTravelTrips, saveTravelTrip, saveTravelVisibility, TravelRequestError, type TravelTrip, type TravelVisibility } from './travelPassport'

export type TravelMutation =
  | { kind: 'save'; trip: TravelTrip }
  | { kind: 'delete'; id: string }
  | { kind: 'visibility'; visibility: TravelVisibility }
export type TravelMutationResult =
  | { kind: 'save'; trip: TravelTrip }
  | { kind: 'delete'; id: string }
  | { kind: 'visibility'; visibility: TravelVisibility }

// A bounded lookup must distinguish a complete collection from an incomplete scan.
async function findTrip(request: ProfileRequest, username: string, id: string, signal: AbortSignal): Promise<TravelTrip | null> {
  let cursor: string | undefined
  const seen = new Set<string>()
  for (let page = 0; page < 10; page++) {
    signal.throwIfAborted()
    const result = await readTravelTrips(request, username, signal, cursor, true)
    const match = result.trips.find(item => item.id === id)
    if (match) return match
    if (!result.nextCursor) return null
    if (seen.has(result.nextCursor)) throw new Error('Repeated travel cursor')
    seen.add(result.nextCursor)
    cursor = result.nextCursor
  }
  throw new Error('Travel lookup incomplete')
}

function matchesTrip(actual: TravelTrip, desired: TravelTrip, today: string) {
  const current = desired.current && desired.endDate >= today
  return actual.id === desired.id && actual.title === desired.title.trim() &&
    actual.destination === desired.destination.trim() && actual.startDate === desired.startDate &&
    actual.endDate === desired.endDate && actual.shared === desired.shared &&
    actual.current === current && actual.lookingForCompanion === (current && desired.lookingForCompanion)
}

/** Read-only recovery, including after a browser restart. */
export async function verifyTravelMutation(request: ProfileRequest, username: string, intent: TravelMutation, signal: AbortSignal, today = new Date().toISOString().slice(0, 10)): Promise<TravelMutationResult | null> {
  signal.throwIfAborted()
  if (intent.kind === 'visibility') {
    const data = await readTravelPassport(request, username, true, signal)
    signal.throwIfAborted()
    return data.visibility === intent.visibility ? intent : null
  }
  const trip = await findTrip(request, username, intent.kind === 'save' ? intent.trip.id : intent.id, signal)
  signal.throwIfAborted()
  if (intent.kind === 'delete' && trip === null) return intent
  if (intent.kind === 'save' && trip && matchesTrip(trip, intent.trip, today)) return { kind: 'save', trip }
  return null
}

/** No mutation replay on uncertain ACK: reconcile by read, never infer success from a partial page. */
export async function executeTravelMutation(request: ProfileRequest, username: string, intent: TravelMutation, signal: AbortSignal): Promise<TravelMutationResult> {
  signal.throwIfAborted()
  const today = new Date().toISOString().slice(0, 10)
  try {
    switch (intent.kind) {
      case 'save': return { kind: 'save', trip: await saveTravelTrip(request, intent.trip, signal) }
      case 'delete': await deleteTravelTrip(request, intent.id, signal); return intent
      case 'visibility': return { kind: 'visibility', visibility: await saveTravelVisibility(request, intent.visibility, signal) }
    }
  } catch (error) {
    signal.throwIfAborted()
    if (error instanceof TravelRequestError && error.status >= 400 && error.status < 500 && error.status !== 408) throw error
    try {
      const verified = await verifyTravelMutation(request, username, intent, signal, today)
      if (verified) return verified
    } catch { /* Incomplete verification is not a confirmed write. */ }
    signal.throwIfAborted()
    throw error
  }
}
