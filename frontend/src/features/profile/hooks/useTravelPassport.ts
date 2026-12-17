import { useEffect, useState } from 'react'
import { useLatest } from '../../../shared/hooks/useLatest'
import { useTravelInvalidation } from './useTravelInvalidation'
import { forgetTravelCache, readTravelCache, travelCacheFresh, useTravelCachedState, useTravelCacheKey, writeTravelCache } from './travelQueryCache'
import type { ProfileRequest } from '../api/profile'
import { readTravelCatalog, readTravelPassport, TravelRequestError, type TravelCatalog, type TravelPassport } from '../api/travelPassport'

export type TravelPassportState = { data: TravelPassport | null; catalog: TravelCatalog | null; busy: boolean; error: boolean; retry: () => void }
type Snapshot = { data: TravelPassport | null; catalog: TravelCatalog | null; status: 'loading' | 'ready' | 'error'; revision?: string }
const initial: Snapshot = { data: null, catalog: null, status: 'loading' }

export function useTravelPassport({ request, username, sessionKey, owner, enabled, revision }: {
  request?: ProfileRequest; username: string; sessionKey?: string; owner: boolean; enabled: boolean; revision?: string
}): TravelPassportState {
  const key = useTravelCacheKey(username, owner && enabled && request && sessionKey ? 'passport' : undefined, sessionKey)
  const scope = enabled && request && sessionKey ? JSON.stringify([sessionKey, username, owner, key, owner ? null : revision]) : null
  const [state, setState] = useTravelCachedState(scope, key, initial)
  const [retryCount, setRetryCount] = useState(0)
  const latest = useLatest(request)

  useEffect(() => {
    if (!scope || !latest.current) return
    const cached = readTravelCache<Snapshot>(key)
    if (retryCount === 0 && travelCacheFresh(key) && cached?.revision === revision && cached?.data) {
      setState(cached)
      return
    }
    const controller = new AbortController()
    const transport = latest.current
    setState(old => owner ? { ...old, status: 'loading' } : initial)
    void readTravelPassport(transport, username, owner, controller.signal).then(async passport => {
      if (controller.signal.aborted) return
      const previous = readTravelCache<Snapshot>(key)?.catalog
      let catalog = previous?.version === passport.catalogVersion ? previous : null
      const next: Snapshot = { data: passport, catalog, status: 'ready', revision }
      setState(next)
      writeTravelCache(key, next)
      if (!catalog && (passport.provinces?.length || (owner && passport.provinces != null))) {
        try {
          const result = await readTravelCatalog(transport, controller.signal)
          if (!controller.signal.aborted && result.version === passport.catalogVersion) {
            catalog = result
            const complete = { ...next, catalog }
            setState(complete)
            writeTravelCache(key, complete)
          }
        } catch { /* Region codes remain valid without the independent catalog. */ }
      }
    }).catch(error => {
      if (controller.signal.aborted) return
      const revoked = !owner || error instanceof TravelRequestError && [401, 403, 404].includes(error.status)
      if (revoked) forgetTravelCache(key)
      setState(old => ({ ...(revoked ? initial : old), status: 'error' }))
    })
    return () => controller.abort()
  }, [scope, key, username, owner, revision, retryCount, latest, setState])

  useTravelInvalidation(Boolean(scope) && owner, state.status === 'loading', ['trips', 'posts'], () => setRetryCount(v => v + 1))
  return { data: scope ? state.data : null, catalog: scope ? state.catalog : null,
    busy: Boolean(scope) && state.status === 'loading', error: Boolean(scope) && state.status === 'error',
    retry: () => setRetryCount(value => value + 1) }
}
