import type { TravelMutation } from '../api/travelMutation'
import type { TravelTrip } from '../api/travelPassport'

type StoragePort = Pick<Storage, 'getItem' | 'setItem' | 'removeItem'>
export type TravelRecovery = { draft: TravelTrip | null; pending: TravelMutation | null }
const empty = (): TravelRecovery => ({ draft: null, pending: null })
const uuid = (value: unknown): value is string => typeof value === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value)
const record = (value: unknown): value is Record<string, unknown> => !!value && typeof value === 'object' && !Array.isArray(value)
const text = (value: unknown, max: number): value is string => typeof value === 'string' && value.length <= max
const day = (value: unknown) => typeof value === 'string' && (value === '' || /^\d{4}-\d{2}-\d{2}$/.test(value))
function validTrip(value: unknown): value is TravelTrip {
  return record(value) && uuid(value.id) && text(value.title, 120) && text(value.destination, 160) &&
    day(value.startDate) && day(value.endDate) && typeof value.shared === 'boolean' &&
    typeof value.current === 'boolean' && typeof value.lookingForCompanion === 'boolean'
}
function validIntent(value: unknown): value is TravelMutation {
  if (!record(value)) return false
  if (value.kind === 'save') return validTrip(value.trip)
  if (value.kind === 'delete') return uuid(value.id)
  return value.kind === 'visibility' && ['private', 'counts', 'details'].includes(String(value.visibility))
}
function valid(value: unknown): value is TravelRecovery {
  return record(value) && (value.draft === null || validTrip(value.draft)) && (value.pending === null || validIntent(value.pending))
}

/** Local recovery only. No credentials, automatic sends, or cross-account reads.
 * One record per account; concurrent changes are detected rather than overwritten.
 */
export function createTravelRecovery(storage: StoragePort, accountId: number) {
  if (!Number.isSafeInteger(accountId) || accountId <= 0) throw new Error('Invalid travel recovery scope')
  const key = 'chatnet:travel-recovery:v1:' + accountId
  let snapshot: string | null | undefined
  function read(): TravelRecovery {
    const raw = storage.getItem(key)
    if (raw === null) { snapshot = null; return empty() }
    if (raw.length > 8192) throw new Error('Invalid travel recovery size')
    const value: unknown = JSON.parse(raw)
    if (!valid(value)) throw new Error('Invalid travel recovery')
    snapshot = raw
    return value
  }
  function write(value: TravelRecovery) {
    if (!valid(value) || snapshot === undefined) throw new Error('Invalid travel recovery write')
    if (storage.getItem(key) !== snapshot) throw new Error('Travel recovery changed in another tab')
    if (!value.draft && !value.pending) { storage.removeItem(key); snapshot = null; return }
    // Serialize only the declared domain fields (never caller-supplied extra properties).
    const cleanTrip = ({ id, title, destination, startDate, endDate, shared, current, lookingForCompanion }: TravelTrip) =>
      ({ id, title, destination, startDate, endDate, shared, current, lookingForCompanion })
    const pending = value.pending
    const clean = { draft: value.draft ? cleanTrip(value.draft) : null, pending: pending?.kind === 'save' ? { kind: 'save', trip: cleanTrip(pending.trip) } : pending?.kind === 'delete' ? { kind: 'delete', id: pending.id } : pending?.kind === 'visibility' ? { kind: 'visibility', visibility: pending.visibility } : null }
    const raw = JSON.stringify(clean)
    storage.setItem(key, raw)
    snapshot = raw
  }
  return { read, write }
}
