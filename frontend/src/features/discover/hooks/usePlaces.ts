import { useEffect, useState } from 'react'
import { requestPlaces, type Place } from '@/shared/api/places'
import { useLatest } from '@/shared/hooks/useLatest'
import { useScopedState } from '@/shared/hooks/useScopedState'
import type { ApiRequest } from '@/shared/types/api'

type Catalog = {items:Place[]; error?:boolean}

export function usePlaces(request: ApiRequest, query: string, enabled: boolean, limit?: number) {
  const api = useLatest(request)
  const [retry, setRetry] = useState(0)
  const [data, setData] = useScopedState<Catalog | null>(JSON.stringify([query, enabled, retry, limit]), null)
  useEffect(() => {
    if (!enabled) return
    const abort = new AbortController()
    const timer = window.setTimeout(async () => {
      try {
        const items = await requestPlaces(api.current, query, abort.signal, limit, 'discover')
        if (!abort.signal.aborted) setData({items})
      } catch {
        if (!abort.signal.aborted) setData({items:[], error:true})
      }
    }, query ? 250 : 0)
    return () => { abort.abort(); clearTimeout(timer) }
  }, [api, query, enabled, retry, setData, limit])
  return {data, retry: () => setRetry(v => v + 1)}
}