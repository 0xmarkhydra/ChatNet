import { isNoteId, isWishCode, validNoteText } from '../api/travelPrivate'

export type PrivateIntent =
  | { kind: 'note'; id: string; content: string; version?: string }
  | { kind: 'delete'; id: string; version?: string }
  | { kind: 'wish'; code: string; saved: boolean }
  | { kind: 'import'; id: string; notes: { id: string; content: string }[]; codes: string[]; rawNotes: string | null; rawWishes: string | null }

type StoragePort = Pick<Storage, 'getItem' | 'setItem' | 'removeItem'>
const record = (v: unknown): v is Record<string, unknown> => !!v && typeof v === 'object' && !Array.isArray(v)
const raw = (v: unknown): v is string | null => v === null || typeof v === 'string'
function readStrings(value: string | null): string[] {
  if (value === null) return []
  const result: unknown = JSON.parse(value)
  if (!Array.isArray(result) || !result.every((x): x is string => typeof x === 'string')) throw new Error('Invalid legacy travel data')
  return result
}
export function readLegacyTravel(storage: StoragePort, username: string) {
  const rawNotes = storage.getItem('travel:notes:' + username)
  const rawWishes = storage.getItem('travel:wish:' + username)
  return { rawNotes, rawWishes, notes: readStrings(rawNotes), codes: readStrings(rawWishes) }
}
export function makeTravelImport(storage: StoragePort, username: string): Extract<PrivateIntent, { kind: 'import' }> | null {
  const { rawNotes, rawWishes, notes, codes } = readLegacyTravel(storage, username)
  if (!notes.length && !codes.length) return null
  if (notes.length > 100 || codes.length > 300 || !notes.every(validNoteText) || !codes.every(isWishCode)) throw new Error('Invalid legacy travel import')
  return { kind: 'import', id: crypto.randomUUID(), notes: notes.map(content => ({ id: crypto.randomUUID(), content: content.trim() })), codes: [...new Set(codes)], rawNotes, rawWishes }
}
export function clearImportedTravel(storage: StoragePort, username: string, intent: Extract<PrivateIntent, { kind: 'import' }>) {
  // Only remove the exact snapshots the server acknowledged; another tab may have changed them.
  const snapshots = [['travel:notes:' + username, intent.rawNotes], ['travel:wish:' + username, intent.rawWishes]] as const
  for (const [key, value] of snapshots) {
    const current = storage.getItem(key)
    if (current !== null && current !== value) throw new Error('Legacy travel data changed during import')
  }
  for (const [key, value] of snapshots) {
    if (storage.getItem(key) === value) storage.removeItem(key)
  }
}
const validVersion = (v: unknown): v is string => typeof v === 'string' && (v === 'new' || Number.isFinite(Date.parse(v)))
function validate(value: unknown): PrivateIntent {
  if (record(value)) {
    if (value.kind === 'note' && isNoteId(value.id) && validNoteText(value.content) && (value.version === undefined || validVersion(value.version))) return { kind: 'note', id: value.id, content: value.content, ...(value.version !== undefined ? { version: value.version } : {}) }
    if (value.kind === 'delete' && isNoteId(value.id) && (value.version === undefined || (validVersion(value.version) && value.version !== 'new'))) return { kind: 'delete', id: value.id, ...(value.version !== undefined ? { version: value.version } : {}) }
    if (value.kind === 'wish' && isWishCode(value.code) && typeof value.saved === 'boolean') return { kind: 'wish', code: value.code, saved: value.saved }
    if (value.kind === 'import' && isNoteId(value.id) && raw(value.rawNotes) && raw(value.rawWishes) &&
      Array.isArray(value.notes) && value.notes.length <= 100 && value.notes.every((n: unknown): n is { id: string; content: string } => record(n) && isNoteId(n.id) && validNoteText(n.content)) &&
      Array.isArray(value.codes) && value.codes.length <= 300 && value.codes.every(isWishCode)) {
      return { kind: 'import', id: value.id, notes: value.notes, codes: value.codes, rawNotes: value.rawNotes, rawWishes: value.rawWishes }
    }
  }
  throw new Error('Invalid private travel recovery')
}
export function createPrivateTravelJournal(storage: StoragePort, accountId: number) {
  if (!Number.isSafeInteger(accountId) || accountId <= 0) throw new Error('Invalid account')
  const key = 'chatnet:travel-private-pending:v1:' + accountId
  let snapshot: string | null | undefined
  function read() {
    const value = storage.getItem(key)
    if (value !== null && value.length > 2_000_000) throw new Error('Travel recovery too large')
    const intent = value === null ? null : validate(JSON.parse(value))
    snapshot = value
    return intent
  }
  function write(intent: PrivateIntent | null) {
    if (snapshot === undefined || storage.getItem(key) !== snapshot) throw new Error('Travel recovery changed')
    if (!intent) { storage.removeItem(key); snapshot = null; return }
    const value = JSON.stringify(validate(intent))
    storage.setItem(key, value)
    snapshot = value
  }
  async function locked<T>(run: () => Promise<T>) {
    if (!navigator.locks) throw new Error('Travel recovery lock unavailable')
    return navigator.locks.request(key, { ifAvailable: true }, async lock => {
      if (!lock) throw new Error('Travel recovery already in use')
      return run()
    })
  }
  return { read, write, locked }
}