import type { TravelMutation } from '../api/travelMutation'
import type { TravelTrip } from '../api/travelPassport'

type StoragePort = Pick<Storage, 'getItem' | 'setItem' | 'removeItem'>
const record = (value: unknown): value is Record<string, unknown> => !!value && typeof value === 'object' && !Array.isArray(value)
const uuid = (value: unknown): value is string => typeof value === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value)
const day = (value: unknown): value is string => typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value)
const text = (value: unknown, max: number): value is string => typeof value === 'string' && value.trim().length > 0 && value.length <= max

function cleanTrip(value: unknown, draft = false): TravelTrip {
  if (!record(value) || !uuid(value.id) || !(draft ? typeof value.title === 'string' && value.title.length <= 120 : text(value.title, 120)) ||
      !(draft ? typeof value.destination === 'string' && value.destination.length <= 160 : text(value.destination, 160)) ||
      !(day(value.startDate) || (draft && value.startDate === '')) || !(day(value.endDate) || (draft && value.endDate === '')) ||
      (!draft && value.endDate < value.startDate) ||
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

export type TravelDraft = { trip: TravelTrip; original: TravelTrip | null }

function cleanDraft(value: unknown): TravelDraft {
  if (!record(value)) throw new Error('Invalid travel draft')
  const trip = cleanTrip(value.trip, true)
  const original = value.original === null ? null : cleanTrip(value.original)
  if (original && original.id !== trip.id) throw new Error('Invalid travel draft baseline')
  return { trip, original }
}

/** One uncertain write and one explicitly saved draft per account and origin. No replay. */
export function createTravelRecovery(storage: StoragePort, accountId: number) {
  if (!Number.isSafeInteger(accountId) || accountId <= 0) throw new Error('Invalid travel account')
  const key = 'chatnet:travel-pending:v1:' + accountId
  const draftKey = 'chatnet:travel-draft:v1:' + accountId
  let snapshot: string | null | undefined
  let draftSnapshot: string | null | undefined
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
  function readDraft(): TravelDraft | null {
    const raw = storage.getItem(draftKey)
    if (raw === null) { draftSnapshot = null; return null }
    if (raw.length > 8192) throw new Error('Invalid travel draft size')
    const value = cleanDraft(JSON.parse(raw))
    draftSnapshot = raw
    return value
  }
  function writeDraft(draft: TravelDraft | null) {
    if (draftSnapshot === undefined || storage.getItem(draftKey) !== draftSnapshot) throw new Error('Travel draft changed')
    if (!draft) { storage.removeItem(draftKey); draftSnapshot = null; return }
    const raw = JSON.stringify(cleanDraft(draft))
    storage.setItem(draftKey, raw)
    draftSnapshot = raw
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
  return { read, write, readDraft, writeDraft, locked }
}