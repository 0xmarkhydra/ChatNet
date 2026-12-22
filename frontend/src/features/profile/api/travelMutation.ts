import type { ProfileRequest } from './profile'
import { deleteTravelTrip, readTravelPassport, readTravelTrips, saveTravelTrip, saveTravelVisibility, TravelRequestError, type TravelTrip, type TravelVisibility } from './travelPassport'

export type TravelMutation =
  | { kind: 'save'; trip: TravelTrip }
  | { kind: 'delete'; id: string }
  | { kind: 'visibility'; visibility: TravelVisibility }

export function isDefinitiveTravelFailure(error: unknown) {
  return error instanceof TravelRequestError && error.status >= 400 && error.status < 500 && error.status !== 408
}

function matchesTrip(actual: TravelTrip, desired: TravelTrip) {
  const current = desired.current && desired.endDate >= new Date().toISOString().slice(0, 10)
  return actual.id === desired.id && actual.title === desired.title.trim() &&
    actual.destination === desired.destination.trim() && actual.startDate === desired.startDate &&
    actual.endDate === desired.endDate && actual.shared === desired.shared &&
    actual.current === current && actual.lookingForCompanion === (current && desired.lookingForCompanion)
}

/** Compare observed server state, not a receipt. Never resend an uncertain mutation. */
export async function verifyTravelMutation(request: ProfileRequest, username: string, intent: TravelMutation, signal: AbortSignal): Promise<TravelMutation | null> {
  signal.throwIfAborted()
  const owner = await readTravelPassport(request, username, true, signal)
  signal.throwIfAborted()
  if (intent.kind === 'visibility') return owner.visibility === intent.visibility ? intent : null
  let cursor: string | undefined
  for (let index = 0; index < 10; index++) {
    const page = await readTravelTrips(request, username, signal, cursor)
    signal.throwIfAborted()
    const ids = page.trips.map(trip => trip.id)
    if (ids.length > 20 || ids.some((id, i) => !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(id) || (i > 0 && id <= ids[i - 1]) || (cursor !== undefined && id <= cursor)) ||
        (page.nextCursor !== null && (!page.nextCursor || ids.length !== 20 || page.nextCursor !== ids.at(-1)))) {
      throw new Error('Invalid travel pagination')
    }
    const match = page.trips.find(trip => trip.id === (intent.kind === 'save' ? intent.trip.id : intent.id))
    if (match) return intent.kind === 'save' && matchesTrip(match, intent.trip) ? { kind: 'save', trip: match } : null
    // Multiple pages do not share a database snapshot; absence across them is not proof.
    if (page.nextCursor === null) return intent.kind === 'delete' && index === 0 ? intent : null
    cursor = page.nextCursor
  }
  return null
}

export async function executeTravelMutation(request: ProfileRequest, username: string, intent: TravelMutation, signal: AbortSignal): Promise<TravelMutation> {
  signal.throwIfAborted()
  try {
    switch (intent.kind) {
      case 'save': return { kind: 'save', trip: await saveTravelTrip(request, intent.trip, signal) }
      case 'delete': await deleteTravelTrip(request, intent.id, signal); return intent
      case 'visibility': return { kind: 'visibility', visibility: await saveTravelVisibility(request, intent.visibility, signal) }
    }
  } catch (error) {
    signal.throwIfAborted()
    if (isDefinitiveTravelFailure(error)) throw error
    try {
      const confirmed = await verifyTravelMutation(request, username, intent, signal)
      if (confirmed) return confirmed
    } catch { /* Preserve the intent for a manual read-only check. */ }
    signal.throwIfAborted()
    throw error
  }
}
