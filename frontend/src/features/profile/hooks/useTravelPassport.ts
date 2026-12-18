import { useEffect, useState } from 'react'
import { useLatest } from '../../../shared/hooks/useLatest'
import { useTravelInvalidation } from './useTravelInvalidation'
import { useScopedState } from '../../../shared/hooks/useScopedState'
import type { ProfileRequest } from '../api/profile'
import { readTravelCatalog, readTravelPassport, type TravelCatalog, type TravelPassport } from '../api/travelPassport'

export type TravelPassportState = { data: TravelPassport | null; catalog: TravelCatalog | null; busy: boolean; error: boolean; retry: () => void }

export function useTravelPassport({ request, username, sessionKey, owner, enabled, revision }: {
  request?: ProfileRequest; username: string; sessionKey?: string; owner: boolean; enabled: boolean; revision?: string
}): TravelPassportState {
  const scope = enabled && request && sessionKey ? JSON.stringify([sessionKey, username, owner, revision]) : null
  const [data, setData] = useScopedState<TravelPassport | null>(scope, null)
  const [catalog, setCatalog] = useScopedState<TravelCatalog | null>(scope, null)
  const [status, setStatus] = useScopedState<'loading' | 'ready' | 'error'>(scope, 'loading')
  const [retryCount, setRetryCount] = useState(0)
  const latest = useLatest(request)

  useEffect(() => {
    if (!scope || !latest.current) return
    const controller = new AbortController()
    const transport = latest.current
    // Keep the owner's current view mounted during same-scope refreshes.
    // A trip write emits invalidations before its itinerary and invitations finish.
    // useScopedState still clears all values immediately on account/scope changes.
    if (!owner) { setData(null); setCatalog(null) }
    setStatus('loading')
    void readTravelPassport(transport, username, owner, controller.signal).then(async passport => {
      if (controller.signal.aborted) return
      setData(passport)
      setCatalog(previous => previous?.version === passport.catalogVersion ? previous : null)
      setStatus('ready')
      if (passport.provinces?.length || (owner && passport.provinces != null)) {
        try {
          const next = await readTravelCatalog(transport, controller.signal)
          if (!controller.signal.aborted && next.version === passport.catalogVersion) setCatalog(next)
        } catch { /* Region codes remain valid without the independent catalog. */ }
      }
    }).catch(() => {
      if (!controller.signal.aborted) setStatus('error')
    })
    return () => controller.abort()
  }, [scope, username, owner, retryCount, latest, setData, setCatalog, setStatus])

  useTravelInvalidation(Boolean(scope) && owner, status === 'loading', ['trips', 'posts'], () => setRetryCount(v => v + 1))
  return { data: scope ? data : null, catalog: scope ? catalog : null,
    busy: Boolean(scope) && status === 'loading', error: Boolean(scope) && status === 'error',
    retry: () => setRetryCount(value => value + 1) }
}
