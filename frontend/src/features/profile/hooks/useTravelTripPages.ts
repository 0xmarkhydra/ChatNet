import { useEffect, useRef, useState } from 'react'
import { useLatest } from '@/shared/hooks/useLatest'
import { useTravelInvalidation } from './useTravelInvalidation'
import { forgetTravelCache, staleTravelCache, travelCacheFresh, useTravelCachedState, useTravelCacheKey, writeTravelCache } from './travelQueryCache'
import { readTravelTrips, TravelRequestError, type TravelTrip } from '../api/travelPassport'
import type { ProfileRequest } from '../api/profile'

type PageState = { trips: TravelTrip[]; cursor: string | null; status: 'loading' | 'ready' | 'error' }
const initial: PageState = { trips: [], cursor: null, status: 'loading' }

export function useTravelTripPages(request: ProfileRequest, username: string, sessionKey: string, enabled = true, query = '') {
  const key = useTravelCacheKey(username, enabled && !query ? 'trips' : undefined, sessionKey)
  const scope = enabled ? JSON.stringify([sessionKey, username, query, key]) : null
  const [state, setState] = useTravelCachedState(scope, key, initial)
  const latestState = useLatest(state)
  const [revision, setRevision] = useState(0)
  const active = useRef<AbortController | null>(null)
  const transport = useLatest(request)
  useEffect(() => {
    if (!scope) return
    if (revision === 0 && travelCacheFresh(key) && latestState.current.status === 'ready') return
    const controller = new AbortController()
    active.current = controller
    setState(old => ({ ...old, status: 'loading' }))
    const load = () => {
      const refresh = async () => {
        const target = latestState.current.trips.length
        let page = await readTravelTrips(transport.current, username, controller.signal, undefined, { q: query })
        const cursors = new Set<string>()
        while (!controller.signal.aborted && page.trips.length < target && page.nextCursor && !cursors.has(page.nextCursor)) {
          const after = page.nextCursor
          cursors.add(after)
          const next = await readTravelTrips(transport.current, username, controller.signal, after, { q: query })
          const trips = [...new Map([...page.trips, ...next.trips].map(trip => [trip.id, trip])).values()]
          page = { trips, nextCursor: next.nextCursor === after || trips.length === page.trips.length ? null : next.nextCursor }
        }
        return page
      }
      void refresh().then(page => {
        if (!controller.signal.aborted) {
          const next: PageState = { trips: page.trips, cursor: page.nextCursor, status: 'ready' }
          setState(next)
          writeTravelCache(key, next)
        }
      }).catch(error => {
        if (!controller.signal.aborted) {
          const revoked = error instanceof TravelRequestError && [401,403,404].includes(error.status)
          if (revoked) forgetTravelCache(key)
          setState(old => ({ ...(revoked ? initial : old), status: 'error' }))
        }
      }).finally(() => { if (active.current === controller) active.current = null })
    }
    const timer = query ? window.setTimeout(load, 350) : undefined
    if (timer === undefined) load()
    return () => { window.clearTimeout(timer); controller.abort(); active.current?.abort(); active.current = null }
  }, [scope, key, username, query, revision, transport, latestState, setState])
  function retry() {
    active.current?.abort()
    active.current = null
    staleTravelCache(key)
    setState(old => ({ ...old, status: 'loading' }))
    setRevision(v => v + 1)
  }
  useTravelInvalidation(!!scope, state.status === 'loading', ['trips'], retry)
  async function more() {
    if (!scope || !state.cursor || active.current) return
    const controller = new AbortController()
    active.current = controller
    setState(old => ({ ...old, status: 'loading' }))
    try {
      const page = await readTravelTrips(transport.current, username, controller.signal, state.cursor, { q: query })
      if (controller.signal.aborted) return
      if (page.nextCursor === state.cursor) throw new Error('Repeated travel cursor')
      const next: PageState = {
        trips: [...new Map([...latestState.current.trips, ...page.trips].map(trip => [trip.id, trip])).values()],
        cursor: page.nextCursor, status: 'ready',
      }
      setState(next)
      writeTravelCache(key, next)
    } catch (error) {
      if (!controller.signal.aborted) {
        const revoked = error instanceof TravelRequestError && [401,403,404].includes(error.status)
        if (revoked) forgetTravelCache(key)
        setState(old => ({ ...(revoked ? initial : old), status: 'error' }))
      }
    } finally {
      if (active.current === controller) active.current = null
    }
  }
  return { trips: state.trips, cursor: state.cursor, busy: enabled && state.status === 'loading', error: enabled && state.status === 'error', retry, more }
}
