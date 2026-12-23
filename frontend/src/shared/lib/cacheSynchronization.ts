/**
 * Session-scoped read-only cache synchronization.
 *
 * Read responses are only committed after the latest revision completes.
 * A mutation invalidates an in-flight GET before its request is sent, while
 * reconnection never replays queued POST/PUT/PATCH/DELETE writes.
 *
 * The caller owns response validation, field-level cache commit and auth.
 */
export type CacheSyncReason = 'initial' | 'online' | 'visible' | 'storage' | 'manual' | 'mutation'
export type CacheSyncResult<T> = {
  reason: CacheSyncReason
  value: T
  revision: number
}

type CacheSyncOptions<T> = {
  read: (signal: AbortSignal) => Promise<T>
  apply: (value: T) => void
  isCurrent: () => boolean
  isOnline?: () => boolean
  onError?: (error: unknown, reason: CacheSyncReason) => void
  onSuccess?: (result: CacheSyncResult<T>) => void
}

export function createCacheSynchronizer<T>(options: CacheSyncOptions<T>) {
  let revision = 0
  let flight: { abort: AbortController; promise: Promise<boolean>; revision: number; reason: CacheSyncReason } | null = null
  let disposed = false
  let held = 0
  let queued: CacheSyncReason | null = null
  const online = () => options.isOnline?.() ?? true
  const valid = () => !disposed && options.isCurrent()

  function invalidate() {
    revision += 1
    flight?.abort.abort()
    flight = null
  }

  async function synchronize(reason: CacheSyncReason): Promise<boolean> {
    if (!valid() || !online()) return false
    if (held > 0) {
      queued = reason
      return false
    }
    // Coalesce concurrent connectivity events into a single authoritative read.
    if (flight) return flight.promise
    const current = ++revision
    const abort = new AbortController()
    const pending = (async () => {
      try {
        const value = await options.read(abort.signal)
        if (current !== revision || !valid() || abort.signal.aborted) return false
        options.apply(value)
        options.onSuccess?.({ reason, value, revision: current })
        return true
      } catch (error) {
        if (current === revision && valid() && !abort.signal.aborted) {
          options.onError?.(error, reason)
        }
        return false
      }
    })()
    flight = { abort, promise: pending, revision: current, reason }
    // Release after registration, even if the read adapter throws synchronously.
    const release = () => {
      if (flight?.promise === pending) flight = null
    }
    void pending.then(release, release)
    return pending
  }

  function beginMutation() {
    invalidate()
    held += 1
    let released = false
    return () => {
      if (released) return
      released = true
      held = Math.max(0, held - 1)
      if (held === 0 && queued && valid()) {
        const reason = queued
        queued = null
        void synchronize(reason)
      }
    }
  }

  function requestRevalidation(reason: CacheSyncReason) {
    if (!valid()) return
    if (held > 0) {
      queued = reason
      return
    }
    // Old offline reads can finish late. Supersede them on reconnect.
    if ((reason === 'online' || reason === 'storage') && flight?.reason !== reason)
      invalidate()
    void synchronize(reason)
  }

  function dispose() {
    disposed = true
    queued = null
    invalidate()
  }

  return {
    synchronize,
    requestRevalidation,
    beginMutation,
    invalidate,
    dispose,
    get revision() { return revision },
  }
}

export type ConnectionEventTarget = Pick<EventTarget, 'addEventListener' | 'removeEventListener'>
/**
 * GET-only wakeups. Registration never executes network requests.
 * storage changes are scoped by account-specific keys from the caller.
 */
export function attachCacheRevalidation(options: {
  events: ConnectionEventTarget
  visibility?: ConnectionEventTarget
  storageKeyPrefix?: string
  onRevalidate: (reason: CacheSyncReason) => void
  isOnline?: () => boolean
  isVisible?: () => boolean
}) {
  const onOnline = () => {
    if (options.isOnline?.() !== false) options.onRevalidate('online')
  }
  const onVisibility = () => {
    if (options.isVisible?.() !== false && options.isOnline?.() !== false)
      options.onRevalidate('visible')
  }
  const onStorage = (event: Event) => {
    if (!options.storageKeyPrefix) return
    const key = (event as StorageEvent).key
    // Exact account-key match; account 25 must not match account 251.
    if (typeof key === 'string' && (key === options.storageKeyPrefix ||
        key.startsWith(options.storageKeyPrefix + ':')))
      options.onRevalidate('storage')
  }
  options.events.addEventListener('online', onOnline)
  options.events.addEventListener('storage', onStorage)
  options.visibility?.addEventListener('visibilitychange', onVisibility)
  let closed = false
  return () => {
    if (closed) return
    closed = true
    options.events.removeEventListener('online', onOnline)
    options.events.removeEventListener('storage', onStorage)
    options.visibility?.removeEventListener('visibilitychange', onVisibility)
  }
}
