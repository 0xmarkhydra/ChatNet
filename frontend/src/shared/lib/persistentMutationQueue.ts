import { mayReplayMutation } from './mutationPolicy'
import { ApiRequestError } from './apiErrors'

/**
 * Browser persistence for explicitly submitted, server-idempotent writes.
 *
 * This is deliberately an allowlisted queue, NOT a generic HTTP outbox:
 * - never stores tokens, sensitive checkout/payment details, or arbitrary bodies
 * - never replays automatically on mount, online events, or tab restoration
 * - marks an operation unconfirmed durably BEFORE starting its request
 * - only settles after a validated ACK or authoritative cart rejection in the same account
 * - leaves ambiguous outcomes for an explicit same-key retry
 *
 * Chat/MLS, toggles, story/comment creation and WebRTC are excluded.
 */
export type CheckoutMutation = Readonly<{
  id: string
  accountId: number
  method: 'POST'
  path: '/api/marketplace/orders'
  sellerId: number
  fingerprint: string
  idempotencyKey: string
  state: 'queued' | 'unconfirmed'
  createdAt: number
  attempts: number
}>

type StoragePort = Pick<Storage, 'getItem' | 'setItem' | 'removeItem'>
export type CheckoutReceipt = { id: number }
type QueueOptions = {
  accountId: number
  storage: StoragePort
  now?: () => number
  isCurrent?: () => boolean
  isOnline?: () => boolean
  onChange?: (items: readonly CheckoutMutation[]) => void
}

const STORE_PREFIX = 'chatnet:mutation-queue:v1:'
// Same-document guard spans different instances of the queue and concurrent
// components for one account. Web Locks at the integration boundary handle
// inter-tab coordination when the browser supports them.
const activeSellers = new Set<string>()
const MAX_ITEMS = 30
const MAX_BYTES = 32_000
const validId = (id: unknown): id is number => Number.isSafeInteger(id) && Number(id) > 0
const validKey = (key: unknown): key is string =>
  typeof key === 'string' && /^[A-Za-z0-9_-]{8,100}$/.test(key)
// A paged cart may exceed 500 characters. The serialized journal is still
// bounded by MAX_BYTES before any request, including all other pending rows.
const validFingerprint = (value: unknown): value is string =>
  typeof value === 'string' && value.length > 0 && value.length <= MAX_BYTES &&
  /^[0-9:|]+$/.test(value)

/** Backend checks the operation key before returning these cart conflicts.
 * A key conflict, generic 409, or transport failure does not prove rejection.
 */
export function isConfirmedCheckoutRejection(error: unknown): error is ApiRequestError {
  return error instanceof ApiRequestError && error.kind === 'http' && error.status === 409 &&
    ['cart changed', 'invalid cart or price unit mismatch', 'product unavailable'].includes(error.message)
}

export class DurableMutationError extends Error {
  constructor(message: string) { super(message); this.name = 'DurableMutationError' }
}
export class MutationNotOnlineError extends Error {
  constructor() { super('Mutation is queued until an explicit online retry'); this.name = 'MutationNotOnlineError' }
}
export class MutationSessionChangedError extends Error {
  constructor() { super('The account/session changed during mutation'); this.name = 'MutationSessionChangedError' }
}
export class MutationInFlightError extends Error {
  constructor() { super('Mutation is already in flight'); this.name = 'MutationInFlightError' }
}

function validRecord(value: unknown, accountId: number): value is CheckoutMutation {
  if (!value || typeof value !== 'object') return false
  const row = value as Partial<CheckoutMutation>
  return row.accountId === accountId && row.method === 'POST' &&
    row.path === '/api/marketplace/orders' && validId(row.sellerId) &&
    validKey(row.idempotencyKey) && row.id === row.idempotencyKey &&
    validFingerprint(row.fingerprint) && (row.state === 'queued' || row.state === 'unconfirmed') &&
    Number.isSafeInteger(row.createdAt) && Number(row.createdAt) >= 0 &&
    Number.isSafeInteger(row.attempts) && Number(row.attempts) >= 0 && Number(row.attempts) <= 10_000
}

export function createPersistentMutationQueue(options: QueueOptions) {
  const { accountId, storage } = options
  if (!validId(accountId)) throw new DurableMutationError('Invalid account scope')
  const storageKey = STORE_PREFIX + accountId
  const inflight = new Set<string>()
  const isCurrent = () => options.isCurrent?.() ?? true
  const isOnline = () => options.isOnline?.() ?? true

  function read(): CheckoutMutation[] {
    let raw: string | null
    try { raw = storage.getItem(storageKey) }
    catch { throw new DurableMutationError('Persistent mutation storage unavailable') }
    if (!raw) return []
    if (raw.length > MAX_BYTES) throw new DurableMutationError('Mutation journal exceeds storage limit')
    let value: unknown
    try { value = JSON.parse(raw) }
    catch { throw new DurableMutationError('Mutation journal is corrupted') }
    if (!Array.isArray(value) || value.length > MAX_ITEMS ||
      !value.every(row => validRecord(row, accountId)) ||
      new Set(value.map(row => row.id)).size !== value.length)
      throw new DurableMutationError('Mutation journal contains invalid records')
    return value
  }

  function write(items: CheckoutMutation[]): void {
    if (items.length > MAX_ITEMS) throw new DurableMutationError('Mutation queue is full')
    const raw = JSON.stringify(items)
    if (raw.length > MAX_BYTES) throw new DurableMutationError('Mutation journal exceeds storage limit')
    try {
      if (items.length) storage.setItem(storageKey, raw)
      else storage.removeItem(storageKey)
    } catch { throw new DurableMutationError('Could not persist mutation outcome') }
    options.onChange?.(items)
  }

  function enqueueCheckout(sellerId: number, key: string, fingerprint: string): CheckoutMutation {
    if (!isCurrent()) throw new MutationSessionChangedError()
    if (!validId(sellerId) || !validKey(key) || !validFingerprint(fingerprint) ||
      !mayReplayMutation('POST', '/api/marketplace/orders',
        { sameAccount: true, sameKey: true, samePayload: true, key }))
      throw new DurableMutationError('Mutation is not eligible for durable replay')
    const items = read()
    const existing = items.find(row => row.id === key)
    if (existing) {
      if (existing.sellerId !== sellerId || existing.fingerprint !== fingerprint)
        throw new DurableMutationError('Idempotency key was reused with another payload')
      return existing
    }
    // A seller can have a prior checkout with an unknown outcome. Even if the
    // cart changes, another key could create a second order.
    if (items.some(row => row.sellerId === sellerId))
      throw new DurableMutationError('Previous checkout for this seller is unconfirmed')
    const item: CheckoutMutation = {
      id: key, accountId, method: 'POST', path: '/api/marketplace/orders',
      sellerId, fingerprint, idempotencyKey: key, state: 'queued',
      createdAt: (options.now ?? Date.now)(), attempts: 0,
    }
    write([...items, item])
    return item
  }

  /**
   * MUST only be called in response to a user action (or explicit workflow
   * decision). A prior commit can have lost its ACK, so only the identical
   * server-verified key and seller are resubmitted.
   */
  async function submitExplicitly(
    key: string,
    request: (intent: CheckoutMutation) => Promise<CheckoutReceipt>,
    onConfirmedRejection?: (intent: CheckoutMutation) => void,
  ): Promise<CheckoutReceipt> {
    if (!isCurrent()) throw new MutationSessionChangedError()
    if (!isOnline()) throw new MutationNotOnlineError()
    if (inflight.has(key)) throw new MutationInFlightError()
    const row = read().find(item => item.id === key)
    if (!row || !mayReplayMutation(row.method, row.path, {
      sameAccount: row.accountId === accountId,
      sameKey: row.idempotencyKey === key,
      samePayload: true,
      key,
    })) throw new DurableMutationError('No verified pending mutation for this account')

    const sellerLock = accountId + ':' + row.sellerId
    if (activeSellers.has(sellerLock)) throw new MutationInFlightError()
    activeSellers.add(sellerLock)
    try {
      // Persist uncertainty before any network call; interrupted processes
      // must never forget a request that might have reached the server.
      write(read().map(item => item.id === key
        ? { ...item, state: 'unconfirmed', attempts: item.attempts + 1 }
        : item))
      inflight.add(key)
      const currentItems = () => {
        if (!isCurrent()) throw new MutationSessionChangedError()
        const items = read()
        const current = items.find(item => item.id === key)
        if (!current || current.sellerId !== row.sellerId ||
          current.fingerprint !== row.fingerprint)
          throw new DurableMutationError('Pending mutation changed during submission')
        return items
      }
      const settle = (beforeRemove?: () => void) => {
        let items = currentItems()
        // Clear the companion intent first. If either storage write fails,
        // retain the journal so recovery can still use the original key.
        if (beforeRemove) {
          beforeRemove()
          items = currentItems()
        }
        write(items.filter(item => item.id !== key))
      }

      let response: CheckoutReceipt
      try {
        response = await request(row)
      } catch (error) {
        if (isConfirmedCheckoutRejection(error))
          settle(() => onConfirmedRejection?.(row))
        throw error
      }
      if (!validId(response?.id)) throw new DurableMutationError('Server did not confirm an order ID')
      settle()
      return response
    } finally {
      inflight.delete(key)
      activeSellers.delete(sellerLock)
    }
  }

  return {
    list: (): readonly CheckoutMutation[] => read(),
    enqueueCheckout,
    submitExplicitly,
    isPending: (key: string) => inflight.has(key),
  }
}
