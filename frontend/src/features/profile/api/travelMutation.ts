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

export type TravelBaseline =
  | { kind: 'trip'; trip: TravelTrip }
  | { kind: 'visibility'; visibility: TravelVisibility }

async function findOwnerTrip(request: ProfileRequest, username: string, id: string, signal: AbortSignal) {
  let cursor: string | undefined
  for (let index = 0; index < 10; index++) {
    const page = await readTravelTrips(request, username, signal, cursor)
    signal.throwIfAborted()
    const ids = page.trips.map(trip => trip.id)
    if (ids.length > 20 || ids.some((id, i) => !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(id) || (i > 0 && id <= ids[i - 1]) || (cursor !== undefined && id <= cursor)) ||
        (page.nextCursor !== null && (!page.nextCursor || ids.length !== 20 || page.nextCursor !== ids.at(-1)))) {
      throw new Error('Invalid travel pagination')
    }
    const trip = page.trips.find(item => item.id === id)
    if (trip) return { trip, completeSinglePage: false }
    if (page.nextCursor === null) return { trip: null, completeSinglePage: index === 0 }
    cursor = page.nextCursor
  }
  return { trip: null, completeSinglePage: false }
}

/** Best-effort preflight only: another device can still write between GET and PUT/DELETE. */
export async function checkTravelBaseline(request: ProfileRequest, username: string, baseline: TravelBaseline, signal: AbortSignal) {
  signal.throwIfAborted()
  const owner = await readTravelPassport(request, username, true, signal)
  signal.throwIfAborted()
  if (baseline.kind === 'visibility') {
    if (owner.visibility !== baseline.visibility) throw new TravelRequestError(409)
    return
  }
  const { trip } = await findOwnerTrip(request, username, baseline.trip.id, signal)
  if (!trip || !matchesTrip(trip, baseline.trip)) throw new TravelRequestError(409)
}

/** Compare observed server state, not a receipt. Never resend an uncertain mutation. */
export async function verifyTravelMutation(request: ProfileRequest, username: string, intent: TravelMutation, signal: AbortSignal): Promise<TravelMutation | null> {
  signal.throwIfAborted()
  const owner = await readTravelPassport(request, username, true, signal)
  signal.throwIfAborted()
  if (intent.kind === 'visibility') return owner.visibility === intent.visibility ? intent : null
  const { trip, completeSinglePage } = await findOwnerTrip(request, username, intent.kind === 'save' ? intent.trip.id : intent.id, signal)
  if (intent.kind === 'save') return trip && matchesTrip(trip, intent.trip) ? { kind: 'save', trip } : null
  // Multiple pages do not share a database snapshot; absence across them is not proof.
  return completeSinglePage ? intent : null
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