import { useEffect, useState } from 'react'
import { requestPlaces, type Place } from '@/shared/api/places'
import { useLatest } from '@/shared/hooks/useLatest'
import { useScopedState } from '@/shared/hooks/useScopedState'
import type { ApiRequest } from '@/shared/types/api'

type Catalog = { items: Place[]; error?: boolean }

/** Shared place catalog read. Debounces typed queries and drops stale responses. */
export function usePlaceCatalog(request: ApiRequest, query: string, enabled: boolean, limit = 80) {
  const api = useLatest(request)
  const [retry, setRetry] = useState(0)
  const [data, setData] = useScopedState<Catalog | null>(JSON.stringify([query, enabled, limit, retry]), null)
  useEffect(() => {
    if (!enabled) return
    const abort = new AbortController()
    const timer = window.setTimeout(async () => {
      try {
        const items = await requestPlaces(api.current, query, abort.signal, limit)
        if (!abort.signal.aborted) setData({ items })
      } catch {
        if (!abort.signal.aborted) setData({ items: [], error: true })
      }
    }, query ? 250 : 0)
    return () => { abort.abort(); clearTimeout(timer) }
  }, [api, query, enabled, limit, retry, setData])
  return { data, retry: () => setRetry(value => value + 1) }
}
