import type { TravelMutation } from '../api/travelMutation'
import type { TravelTrip } from '../api/travelPassport'

type StoragePort = Pick<Storage, 'getItem' | 'setItem' | 'removeItem'>
const record = (value: unknown): value is Record<string, unknown> => !!value && typeof value === 'object' && !Array.isArray(value)
const uuid = (value: unknown): value is string => typeof value === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value)
const day = (value: unknown): value is string => typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value)
const text = (value: unknown, max: number): value is string => typeof value === 'string' && value.trim().length > 0 && value.length <= max

function cleanTrip(value: unknown): TravelTrip {
  if (!record(value) || !uuid(value.id) || !text(value.title, 120) || !text(value.destination, 160) ||
      !day(value.startDate) || !day(value.endDate) || value.endDate < value.startDate ||
      typeof value.shared !== 'boolean' || typeof value.current !== 'boolean' || typeof value.lookingForCompanion !== 'boolean' ||
      (value.lookingForCompanion && !value.current)) throw new Error('Invalid travel recovery trip')
  const { id, title, destination, startDate, endDate, shared, current, lookingForCompanion } = value
  return { id, title, destination, startDate, endDate, shared, current, lookingForCompanion }
}

function cleanIntent(value: unknown): TravelMutation {
  if (record(value)) {
    if (value.kind === 'save') return { kind: 'save', trip: cleanTrip(value.trip) }
    if (value.kind === 'delete' && uuid(value.id)) return { kind: 'delete', id: value.id }
    if (value.kind === 'visibility' && (value.visibility === 'private' || value.visibility === 'counts' || value.visibility === 'details'))
      return { kind: 'visibility', visibility: value.visibility }
  }
  throw new Error('Invalid travel recovery intent')
}

/** One uncertain write per account and origin. No token, no automatic replay. */
export function createTravelRecovery(storage: StoragePort, accountId: number) {
  if (!Number.isSafeInteger(accountId) || accountId <= 0) throw new Error('Invalid travel account')
  const key = 'chatnet:travel-pending:v1:' + accountId
  let snapshot: string | null | undefined
  function read(): TravelMutation | null {
    const raw = storage.getItem(key)
    if (raw === null) { snapshot = null; return null }
    if (raw.length > 8192) throw new Error('Invalid travel recovery size')
    const intent = cleanIntent(JSON.parse(raw))
    snapshot = raw
    return intent
  }
  function write(intent: TravelMutation | null) {
    if (snapshot === undefined || storage.getItem(key) !== snapshot) throw new Error('Travel recovery changed')
    if (!intent) { storage.removeItem(key); snapshot = null; return }
    const raw = JSON.stringify(cleanIntent(intent))
    storage.setItem(key, raw)
    snapshot = raw
  }
  // Hold the origin-wide lock until the write/verification finishes. If unavailable,
  // fail closed instead of allowing a second tab to discard or resend the intent.
  async function locked<T>(run: () => Promise<T>): Promise<T> {
    if (!navigator.locks) throw new Error('Travel recovery lock unavailable')
    return navigator.locks.request(key, { ifAvailable: true }, async lock => {
      if (!lock) throw new Error('Travel recovery already in use')
      return run()
    })
  }
  return { read, write, locked }
}
