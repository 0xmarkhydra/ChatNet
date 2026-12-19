import { useEffect, useRef, useState } from 'react'
import { useLatest } from '@/shared/hooks/useLatest'
import { useTravelInvalidation } from './useTravelInvalidation'
import { useScopedState } from '@/shared/hooks/useScopedState'
import { forgetTravelCache, staleTravelCache, travelCacheFresh, useTravelCachedState, useTravelCacheKey, writeTravelCache } from './travelQueryCache'
import { TravelRequestError } from '../api/travelPassport'
import type { ProfileRequest } from '../api/profile'
import { readTravelAnnual, readTravelCheckins, type TravelCheckin, type TravelYear } from '../api/travelPrivate'

const emptySearch: { items: TravelCheckin[]; cursor: number | null; status: 'loading' | 'ready' | 'error' } = { items: [], cursor: null, status: 'loading' }
export function useTravelCheckinSearch(request: ProfileRequest, sessionKey: string, query: string) {
  const q = query.trim()
  const scope = q ? JSON.stringify([sessionKey, q]) : null
  const [state, setState] = useScopedState(scope, emptySearch)
  const transport = useLatest(request)
  const active = useRef<AbortController | null>(null)
  const [revision, setRevision] = useState(0)
  useEffect(() => {
    if (!scope) return
    const controller = new AbortController()
    active.current = controller
    const timer = window.setTimeout(() => {
      void readTravelCheckins(transport.current, controller.signal, q).then(page => {
        if (!controller.signal.aborted) setState({ items: page.checkins, cursor: page.nextCursor, status: 'ready' })
      }).catch(() => {
        if (!controller.signal.aborted) setState(old => ({ ...old, status: 'error' }))
      }).finally(() => { if (active.current === controller) active.current = null })
    }, 350)
    return () => { window.clearTimeout(timer); controller.abort(); active.current?.abort(); active.current = null }
  }, [scope, q, revision, transport, setState])
  function retry() {
    active.current?.abort(); active.current = null; setState(emptySearch); setRevision(v => v + 1)
  }
  useTravelInvalidation(!!scope, state.status === 'loading', ['posts'], retry)
  async function more() {
    if (!scope || !state.cursor || active.current) return
    const controller = new AbortController()
    active.current = controller
    setState(old => ({ ...old, status: 'loading' }))
    try {
      const page = await readTravelCheckins(transport.current, controller.signal, q, state.cursor)
      if (!controller.signal.aborted) setState(old => ({ items: [...new Map([...old.items, ...page.checkins].map(v => [v.postId, v])).values()], cursor: page.nextCursor, status: 'ready' }))
    } catch { if (!controller.signal.aborted) setState(old => ({ ...old, status: 'error' })) }
    finally { if (active.current === controller) active.current = null }
  }
  return { ...state, busy: !!scope && state.status === 'loading', error: !!scope && state.status === 'error', more, retry }
}

const emptyAnnual: { years: TravelYear[]; status: 'loading' | 'ready' | 'error' } = { years: [], status: 'loading' }
export function useTravelAnnual(request: ProfileRequest, sessionKey: string, enabled: boolean) {
  const key = useTravelCacheKey(undefined, enabled ? 'annual' : undefined, sessionKey)
  const scope = enabled ? JSON.stringify([sessionKey, key]) : null
  const [state, setState] = useTravelCachedState(scope, key, emptyAnnual)
  const [revision, setRevision] = useState(0)
  const transport = useLatest(request)
  useEffect(() => {
    if (!scope) return
    if (revision === 0 && travelCacheFresh(key)) return
    const controller = new AbortController()
    void readTravelAnnual(transport.current, controller.signal).then(years => {
      if (!controller.signal.aborted) {
        const next = { years, status: 'ready' as const }
        setState(next)
        writeTravelCache(key, next)
      }
    }).catch(error => {
      if (!controller.signal.aborted) {
        const revoked = error instanceof TravelRequestError && [401,403,404].includes(error.status)
        if (revoked) forgetTravelCache(key)
        setState(old => ({ ...(revoked ? emptyAnnual : old), status: 'error' }))
      }
    })
    return () => controller.abort()
  }, [scope, key, revision, transport, setState])
  function retry() { staleTravelCache(key); setRevision(v => v + 1) }
  useTravelInvalidation(!!scope, state.status === 'loading', ['trips', 'posts', 'resources'], retry)
  return { ...state, retry }
}
