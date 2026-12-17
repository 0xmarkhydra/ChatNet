import { useCallback, useContext, useEffect, useState, type SetStateAction } from 'react'
import { SessionContext } from '@/shared/context/SessionContext'

export const TRAVEL_FRESH_MS = 60_000
const RETENTION_MS = 10 * 60_000
type Entry = { value: unknown; updated: number; stale: boolean }
const entries = new Map<string, Entry>()
let activeSession: string | null = null
export function clearTravelQueryCache() { entries.clear(); activeSession = null }

// Memory only. No visitor data or tokens; a new authenticated identity discards old snapshots.
export function useTravelCacheKey(username: string | undefined, resource: string | undefined, sessionKey?: string) {
  const context = useContext(SessionContext)
  const session = context?.session
  const identity = session ? JSON.stringify([session.sessionId, session.user.id]) : null
  useEffect(() => {
    if (activeSession !== identity) {
      entries.clear()
      activeSession = identity
    }
  }, [identity])
  if (!session || !resource || (sessionKey !== undefined && session.sessionId !== sessionKey) ||
      (username !== undefined && username.toLowerCase() !== session.user.username.toLowerCase())) return null
  return JSON.stringify([identity, session.user.username.toLowerCase(), resource])
}

export function readTravelCache<T>(key: string | null): T | undefined {
  if (!key) return undefined
  const entry = entries.get(key)
  if (!entry || Date.now() - entry.updated >= RETENTION_MS) return undefined
  return entry.value as T
}
export function travelCacheFresh(key: string | null) {
  const entry = key ? entries.get(key) : undefined
  return !!entry && !entry.stale && Date.now() - entry.updated < TRAVEL_FRESH_MS
}
export function writeTravelCache<T>(key: string | null, value: T) {
  if (!key || JSON.parse(key)[0] !== activeSession) return
  entries.delete(key)
  entries.set(key, { value, updated: Date.now(), stale: false })
  while (entries.size > 40) {
    const first = entries.keys().next().value
    if (first === undefined) break
    entries.delete(first)
  }
}
export function staleTravelCache(key: string | null) {
  const entry = key ? entries.get(key) : undefined
  if (entry) entry.stale = true
}
export function forgetTravelCache(key: string | null) {
  if (key) entries.delete(key)
}
function invalidate(event: Event) {
  const detail = (event as CustomEvent<{ sessionId?: string }>).detail
  if (event.type !== 'online' && (!activeSession || JSON.parse(activeSession)[0] !== detail?.sessionId)) return
  for (const entry of entries.values()) entry.stale = true
}
// Also invalidate snapshots belonging to currently unmounted tabs.
if (typeof window !== 'undefined') {
  window.addEventListener('chatnet:travel-updated', invalidate)
  window.addEventListener('chatnet:sse-reconnected', invalidate)
  window.addEventListener('online', invalidate)
}

type Scoped<T> = { scope: string | null; epoch: number; value: T }
// A different scope gets its own snapshot immediately; late callbacks cannot write into it.
export function useTravelCachedState<T>(scope: string | null, cacheKey: string | null, initial: T): [T, (value: SetStateAction<T>) => void] {
  const [state, setState] = useState<Scoped<T>>(() => ({ scope, epoch: 0, value: readTravelCache<T>(cacheKey) ?? initial }))
  let current = state
  if (state.scope !== scope) {
    current = { scope, epoch: state.epoch + 1, value: readTravelCache<T>(cacheKey) ?? initial }
    setState(current)
  }
  const epoch = current.epoch
  const setValue = useCallback((next: SetStateAction<T>) => {
    setState(previous => {
      if (previous.epoch !== epoch) return previous
      const value = typeof next === 'function' ? (next as (old: T) => T)(previous.value) : next
      return Object.is(value, previous.value) ? previous : { ...previous, value }
    })
  }, [epoch])
  return [current.value, setValue]
}
