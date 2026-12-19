import { useContext, useEffect, useRef } from 'react'
import { SessionContext } from '@/shared/context/SessionContext'
import { useLatest } from '@/shared/hooks/useLatest'
import { TRAVEL_FRESH_MS } from './travelQueryCache'

type TravelScope = 'journal' | 'wishes' | 'private' | 'trips' | 'resources' | 'posts'
type TravelUpdate = { sessionId: string; scope: TravelScope }

// SSE is an invalidation hint, not a mutation acknowledgement. Retain a dirty
// flag during writes/pagination, and re-read after reconnect or resume.
export function useTravelInvalidation(
  enabled: boolean,
  blocked: boolean,
  scopes: readonly TravelScope[],
  refresh: () => void,
) {
  const context = useContext(SessionContext)
  const sessionId = context?.session.sessionId
  const userId = context?.session.user.id
  const latest = useLatest({ context, scopes, refresh, blocked, enabled })
  const dirty = useRef<{ sessionId: string; userId: number; pending: boolean; lastRefresh: number } | null>(null)
  useEffect(() => {
    if (!enabled || !sessionId || !userId) {
      dirty.current = null
      return
    }
    if (dirty.current?.sessionId !== sessionId || dirty.current.userId !== userId) {
      dirty.current = { sessionId, userId, pending: false, lastRefresh: Date.now() }
    }
    const state = dirty.current
    let timer: number | undefined
    const current = () => {
      const session = latest.current.context?.sessionRef.current
      return session?.sessionId === sessionId && session.user.id === userId
    }
    const schedule = () => {
      if (!current() || blocked || !state.pending || timer !== undefined || document.visibilityState === 'hidden') return
      timer = window.setTimeout(() => {
        timer = undefined
        if (!current() || latest.current.blocked || !latest.current.enabled || document.visibilityState === 'hidden') return
        state.pending = false
        state.lastRefresh = Date.now()
        latest.current.refresh()
      }, 350)
    }
    const queue = () => {
      if (!current()) return
      state.pending = true
      schedule()
    }
    const update = (event: Event) => {
      const detail = (event as CustomEvent<TravelUpdate>).detail
      if (detail?.sessionId === sessionId && latest.current.scopes.includes(detail.scope)) queue()
    }
    const reconnect = (event: Event) => {
      if ((event as CustomEvent<{ sessionId: string }>).detail?.sessionId === sessionId) queue()
    }
    const visible = () => {
      if (document.visibilityState !== 'visible') return
      if (state.pending) schedule()
      else if (Date.now() - state.lastRefresh >= TRAVEL_FRESH_MS) queue()
    }
    window.addEventListener('chatnet:travel-updated', update)
    window.addEventListener('chatnet:sse-reconnected', reconnect)
    window.addEventListener('online', queue)
    document.addEventListener('visibilitychange', visible)
    schedule()
    return () => {
      window.clearTimeout(timer)
      window.removeEventListener('chatnet:travel-updated', update)
      window.removeEventListener('chatnet:sse-reconnected', reconnect)
      window.removeEventListener('online', queue)
      document.removeEventListener('visibilitychange', visible)
    }
  }, [enabled, blocked, sessionId, userId, latest])
}
