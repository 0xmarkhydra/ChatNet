import { useEffect, useRef, useState } from 'react'
import { useLatest } from '@/shared/hooks/useLatest'
import { useTravelInvalidation } from './useTravelInvalidation'
import { useScopedState } from '@/shared/hooks/useScopedState'
import { readTravelTrips, type TravelTrip } from '../api/travelPassport'
import type { ProfileRequest } from '../api/profile'

type PageState = { trips: TravelTrip[]; cursor: string | null; status: 'loading' | 'ready' | 'error' }
const initial: PageState = { trips: [], cursor: null, status: 'loading' }

export function useTravelTripPages(request: ProfileRequest, username: string, sessionKey: string, enabled = true, query = '') {
  const scope = enabled ? JSON.stringify([sessionKey, username, query]) : null
  const [state, setState] = useScopedState(scope, initial)
  const [revision, setRevision] = useState(0)
  const active = useRef<AbortController | null>(null)
  const transport = useLatest(request)
  useEffect(() => {
    if (!scope) return
    const controller = new AbortController()
    active.current = controller
    const load = () => {
      void readTravelTrips(transport.current, username, controller.signal, undefined, { q: query }).then(page => {
        if (!controller.signal.aborted) setState({ trips: page.trips, cursor: page.nextCursor, status: 'ready' })
      }).catch(() => {
        if (!controller.signal.aborted) setState(old => ({ ...old, status: 'error' }))
      }).finally(() => { if (active.current === controller) active.current = null })
    }
    const timer = query ? window.setTimeout(load, 350) : undefined
    if (timer === undefined) load()
    return () => { window.clearTimeout(timer); controller.abort(); active.current?.abort(); active.current = null }
  }, [scope, username, query, revision, transport, setState])
  function retry() {
    active.current?.abort()
    active.current = null
    setState(initial)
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
      setState(old => ({
        trips: [...new Map([...old.trips, ...page.trips].map(trip => [trip.id, trip])).values()],
        cursor: page.nextCursor, status: 'ready',
      }))
    } catch {
      if (!controller.signal.aborted) setState(old => ({ ...old, status: 'error' }))
    } finally {
      if (active.current === controller) active.current = null
    }
  }
  return { trips: state.trips, cursor: state.cursor, busy: enabled && state.status === 'loading', error: enabled && state.status === 'error', retry, more }
}
