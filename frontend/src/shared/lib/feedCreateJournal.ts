import type { ApiRequest } from '../types/api'
import { API } from './config'

export type FeedJournalState = 'queued' | 'unconfirmed' | 'review'
export type FeedJournalEntry = Readonly<{
  key: string
  path: string
  body: string
  createdAt: number
  attempts: number
  nextAttemptAt: number
  state: FeedJournalState
}>
type JournalPort = {
  read: (scope: string) => Promise<unknown>
  write: (scope: string, rows: readonly FeedJournalEntry[]) => Promise<void>
  lock: <T>(scope: string, work: () => Promise<T>) => Promise<T>
}
type Options = { scope: string; port: JournalPort; isCurrent: () => boolean; isOnline?: () => boolean; now?: () => number }
const MAX_ITEMS = 20
const MAX_BYTES = 512_000
const MAX_ATTEMPTS = 8
export const FEED_JOURNAL_MAX_AGE = 24 * 60 * 60 * 1000
const bytes = (text: string) => new TextEncoder().encode(text).length
const validKey = (key: unknown): key is string => typeof key === 'string' && /^[A-Za-z0-9_-]{22,100}$/.test(key)
export const isFeedCreatePath = (path: string) => path === '/api/posts' || path === '/api/stories' || /^\/api\/posts\/[1-9]\d*\/comments$/.test(path)
const validNumber = (n: unknown): n is number => Number.isSafeInteger(n) && Number(n) >= 0

function validBody(body: unknown): body is string {
  if (typeof body !== 'string' || bytes(body) > 128_000) return false
  try {
    const parsed: unknown = JSON.parse(body)
    return !!parsed && typeof parsed === 'object' && !Array.isArray(parsed)
  } catch { return false }
}

function validRow(value: unknown): value is FeedJournalEntry {
  if (!value || typeof value !== 'object') return false
  const row = value as Partial<FeedJournalEntry>
  return validKey(row.key) && typeof row.path === 'string' && isFeedCreatePath(row.path) && validBody(row.body)
    && validNumber(row.createdAt) && validNumber(row.nextAttemptAt) && validNumber(row.attempts) && row.attempts <= MAX_ATTEMPTS
    && (row.state === 'queued' ? row.attempts === 0 : (row.state === 'unconfirmed' || row.state === 'review') && row.attempts > 0)
}

function retryAfter(response: Response, now: number) {
  const value = response.headers.get('Retry-After')
  if (!value) return 0
  const until = /^\d+$/.test(value) ? now + Number(value) * 1000 : Date.parse(value)
  return Number.isSafeInteger(until) ? Math.max(0, until) : Number.MAX_SAFE_INTEGER
}

async function confirmed(row: FeedJournalEntry, response: Response) {
  if (!response.ok) return false
  try {
    const value = await response.clone().json()
    if (!Number.isSafeInteger(value?.id) || value.id <= 0) return false
    const postId = /^\/api\/posts\/([1-9]\d*)\/comments$/.exec(row.path)?.[1]
    if (postId) return String(value.id) === postId && Array.isArray(value.comments)
    if (row.path === '/api/stories') {
      const body = JSON.parse(row.body)
      return body.attachment ? !!value.attachment && typeof value.attachment === 'object'
        : typeof value.text === 'string' && !!value.text && typeof value.background === 'string' && !!value.background
    }
    return true
  } catch { return false }
}

export class FeedJournalError extends Error {
  constructor(message: string) { super(message); this.name = 'FeedJournalError' }
}

export function createFeedCreateJournal({ scope, port, isCurrent, isOnline = () => true, now = Date.now }: Options) {
  if (!scope) throw new FeedJournalError('Missing Feed journal scope')
  function current() {
    if (!isCurrent()) throw new FeedJournalError('Feed session changed')
  }
  async function read(): Promise<FeedJournalEntry[]> {
    current()
    const raw = await port.read(scope)
    current()
    if (raw === undefined) return []
    if (!Array.isArray(raw) || raw.length > MAX_ITEMS || !raw.every(validRow)
      || new Set(raw.map(row => row.key)).size !== raw.length || bytes(JSON.stringify(raw)) > MAX_BYTES)
      throw new FeedJournalError('Feed journal is invalid')
    return raw
  }
  async function write(rows: FeedJournalEntry[]) {
    current()
    if (rows.length > MAX_ITEMS || bytes(JSON.stringify(rows)) > MAX_BYTES) throw new FeedJournalError('Feed journal is full')
    await port.write(scope, rows)
    current()
  }
  const locked = <T>(work: () => Promise<T>) => port.lock(scope, work)

  async function enqueue(path: string, key: string, body: string) {
    if (!isFeedCreatePath(path) || !validKey(key) || !validBody(body)) throw new FeedJournalError('Invalid Feed intent')
    return locked(async () => {
      const rows = await read()
      const old = rows.find(row => row.key === key)
      if (old) {
        if (old.path !== path || old.body !== body) throw new FeedJournalError('Feed key reused with another request')
        return old
      }
      if (rows.some(row => row.path === path)) throw new FeedJournalError('Previous Feed submission needs confirmation')
      const entry: FeedJournalEntry = { path, key, body, createdAt: now(), attempts: 0, nextAttemptAt: 0, state: 'queued' }
      await write([...rows, entry])
      return entry
    })
  }

  async function submit(key: string, request: ApiRequest, reconcile?: (response: Response) => void | Promise<void>): Promise<Response> {
    // Exclusive across tabs for this scope, including the network attempt.
    return locked(async () => {
      const rows = await read()
      const entry = rows.find(row => row.key === key)
      if (!entry) throw new FeedJournalError('No pending Feed submission')
      if (!isOnline()) throw new FeedJournalError('Offline: Feed submission remains queued')
      if (entry.state === 'review' || entry.attempts >= MAX_ATTEMPTS || now() - entry.createdAt > FEED_JOURNAL_MAX_AGE)
        throw new FeedJournalError('Feed submission requires review')
      if (now() < entry.nextAttemptAt) throw new FeedJournalError('Feed retry deferred')
      const attempt = entry.attempts + 1
      const marked: FeedJournalEntry = { ...entry, attempts: attempt, state: 'unconfirmed', nextAttemptAt: now() + 1000 * 2 ** (attempt - 1) }
      const update = (next: FeedJournalEntry) => write(rows.map(row => row.key === key ? next : row))
      const remove = () => write(rows.filter(row => row.key !== key))
      // Await the IndexedDB transaction completion BEFORE sending.
      await update(marked)
      current()
      const response = await request(marked.path, {
        method: 'POST', body: marked.body,
        headers: { 'Content-Type': 'application/json', 'Idempotency-Key': marked.key },
      })
      current()
      if (await confirmed(marked, response)) {
        current()
        // Manual recovery must reconcile before releasing the route lock.
        // A failed local commit retains the same key for explicit recovery.
        await reconcile?.(response.clone())
        current()
        await remove()
        return response
      }
      current()
      // Only a first, definitive validation rejection may release a draft.
      // A rejection after an uncertain attempt never proves the original failed.
      if (attempt === 1 && [400, 413, 415, 422].includes(response.status)) {
        await remove()
        return response
      }
      const permanent = [400, 403, 404, 409, 410, 413, 415, 422].includes(response.status)
      await update({
        ...marked,
        state: permanent ? 'review' : 'unconfirmed',
        nextAttemptAt: Math.max(marked.nextAttemptAt, retryAfter(response, now())),
      })
      // Keep the existing caller's draft/unconfirmed behavior even if a later
      // replay is rejected or the acknowledgement has an invalid shape.
      return Response.json({ error: 'Feed submission is unconfirmed. Review the pending queue.' }, { status: 503 })
    })
  }

  async function discardQueued(key: string) {
    return locked(async () => {
      const rows = await read()
      const entry = rows.find(row => row.key === key)
      if (!entry || entry.attempts !== 0) throw new FeedJournalError('Only an unsent draft can be discarded')
      await write(rows.filter(row => row.key !== key))
    })
  }

  return { enqueue, submit, discardQueued, list: () => locked(read) }
}

async function transact<T>(mode: IDBTransactionMode, scope: string, run: (store: IDBObjectStore, scope: string) => IDBRequest<T>): Promise<T> {
  const db = await new Promise<IDBDatabase>((resolve, reject) => {
    const open = indexedDB.open('chatnet-feed-create-journal', 1)
    open.onupgradeneeded = () => open.result.createObjectStore('intents')
    open.onsuccess = () => resolve(open.result)
    open.onerror = () => reject(open.error)
    open.onblocked = () => reject(new FeedJournalError('Feed journal storage blocked'))
  })
  try {
    return await new Promise<T>((resolve, reject) => {
      const tx = db.transaction('intents', mode)
      const request = run(tx.objectStore('intents'), scope)
      tx.oncomplete = () => resolve(request.result)
      tx.onabort = tx.onerror = () => reject(tx.error ?? new FeedJournalError('Feed journal transaction failed'))
    })
  } finally { db.close() }
}

export function feedJournalEnabled() {
  return import.meta.env.VITE_FEED_CREATE_IDEMPOTENCY === '1' && import.meta.env.VITE_FEED_CREATE_PERSISTENCE === '1'
}

export function createBrowserFeedJournal(accountId: number, sessionId: string, isCurrent: () => boolean) {
  if (!feedJournalEnabled() || !Number.isSafeInteger(accountId) || accountId <= 0 || !sessionId
    || typeof indexedDB === 'undefined' || typeof navigator === 'undefined' || !navigator.locks)
    throw new FeedJournalError('Feed journal unavailable')
  const scope = JSON.stringify([API, accountId, sessionId])
  return createFeedCreateJournal({
    scope, isCurrent,
    isOnline: () => navigator.onLine !== false,
    port: {
      read: scope => transact('readonly', scope, (store, key) => store.get(key)),
      write: async (scope, rows) => {
        await transact('readwrite', scope, (store, key) => store.put(rows, key))
        window.dispatchEvent(new Event('chatnet-feed-journal-change'))
      },
      lock: async (scope, work) => await navigator.locks.request('chatnet-feed-journal:' + scope, { mode: 'exclusive' }, work),
    },
  })
}
