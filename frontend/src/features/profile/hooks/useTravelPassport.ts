import { useEffect, useState } from 'react'
import { useLatest } from '../../../shared/hooks/useLatest'
import { useScopedState } from '../../../shared/hooks/useScopedState'
import type { ProfileRequest } from '../api/profile'
import { readTravelCatalog, readTravelPassport, TravelRequestError, type TravelCatalog, type TravelPassport } from '../api/travelPassport'
import { subscribeTravelRefresh } from '../utils/travelRefresh'

export type TravelPassportState = { data: TravelPassport | null; catalog: TravelCatalog | null; busy: boolean; error: boolean; stale?: boolean; retry: () => void }

export function useTravelPassport({ request, username, sessionKey, owner, enabled, revision }: {
  request?: ProfileRequest; username: string; sessionKey?: string; owner: boolean; enabled: boolean; revision?: string
}): TravelPassportState {
  const [retryCount, setRetryCount] = useState(0)
  const scope = enabled && request && sessionKey ? JSON.stringify([sessionKey, username, owner, revision, retryCount]) : null
  const cacheScope = scope && owner ? JSON.stringify([sessionKey, username, revision]) : null
  const [snapshot, setSnapshot] = useScopedState<TravelPassport | null>(cacheScope, null)
  const latestSnapshot = useLatest(snapshot)
  const [data, setData] = useScopedState<TravelPassport | null>(scope, null)
  const [catalog, setCatalog] = useScopedState<TravelCatalog | null>(scope, null)
  const [status, setStatus] = useScopedState<'loading' | 'ready' | 'error' | 'stale'>(scope, 'loading')
  const latest = useLatest(request)

  useEffect(() => {
    if (!scope || !latest.current) return
    const controller = new AbortController()
    const transport = latest.current
    void readTravelPassport(transport, username, owner, controller.signal).then(async passport => {
      if (controller.signal.aborted) return
      setData(passport)
      if (cacheScope) setSnapshot(passport)
      setStatus('ready')
      if (passport.provinces?.length) {
        try {
          const next = await readTravelCatalog(transport, controller.signal)
          if (!controller.signal.aborted && next.version === passport.catalogVersion) setCatalog(next)
        } catch { /* Region codes remain valid without the independent catalog. */ }
      }
    }).catch(error => {
      if (controller.signal.aborted) return
      // Only reuse an owner's same-scope snapshot during a transport outage.
      // Never reuse on HTTP denial, malformed response, or visitor privacy changes.
      if (cacheScope && navigator.onLine === false && error instanceof TypeError && latestSnapshot.current) {
        setData(latestSnapshot.current)
        setStatus('stale')
      } else {
        if (error instanceof TravelRequestError && error.status < 500) setSnapshot(null)
        setStatus('error')
      }
    })
    return () => controller.abort()
  }, [scope, cacheScope, username, owner, latest, latestSnapshot, setSnapshot, setData, setCatalog, setStatus])

  // A remote visibility/check-in change may not have a local post-cache event.
  useEffect(() => {
    if (!scope) return
    return subscribeTravelRefresh(username, () => setRetryCount(value => value + 1))
  }, [scope, username])

  return { data: scope ? data : null, catalog: scope ? catalog : null,
    busy: Boolean(scope) && status === 'loading', error: Boolean(scope) && status === 'error', stale: Boolean(scope) && status === 'stale',
    retry: () => setRetryCount(value => value + 1) }
}
