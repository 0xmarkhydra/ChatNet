import { useEffect } from 'react'
import type { Place, PlaceLabel } from '@/shared/api/places'
import type { ApiRequest } from '@/shared/types/api'
import { useLatest } from '@/shared/hooks/useLatest'
import { useScopedState } from '@/shared/hooks/useScopedState'

export const placePageSize = 24
type Page = { items: Place[]; regions: PlaceLabel[]; total: number; nextOffset: number | null }
type State = { data: Page | null; loading: boolean; failed: boolean; attempt: number }
type Filters = { query: string; province: string; category?: string; saved: boolean }

function validPlace(p: Place) {
  return p && typeof p.id === 'string' && typeof p.name === 'string' &&
    Number.isFinite(p.latitude) && Number.isFinite(p.longitude) && ['area','province','poi'].includes(p.kind)
}

async function fetchPage(request: ApiRequest, scope: string, offset: number, limit: number, signal: AbortSignal): Promise<Page> {
  const params = new URLSearchParams(scope)
  params.set('limit', String(limit))
  if (offset) params.set('offset', String(offset))
  const response = await request('/api/feed/places?' + params, { signal, cache: 'no-store' })
  if (!response.ok) throw Error('Places unavailable')
  const raw = await response.json()
  // Older servers return arrays without paging metadata during a rolling upgrade.
  if (Array.isArray(raw)) {
    const items = (raw as Place[]).filter(validPlace)
    const regions = items.filter(p => p.kind === 'province').map(p => ({id:p.provinceCode,name:p.name}))
    return { items, regions, total: offset + items.length, nextOffset: raw.length >= limit ? offset + raw.length : null }
  }
  const {items, regions, total, nextOffset} = raw
  if (!Array.isArray(items) || !Number.isSafeInteger(total) || total < 0 ||
    (nextOffset !== null && (!Number.isSafeInteger(nextOffset) || nextOffset <= offset || nextOffset > 8000))) {
    throw Error('Invalid discovery page')
  }
  return { items: items.filter(validPlace), regions: Array.isArray(regions) ? regions : [], total, nextOffset }
}

function usePage(request: ApiRequest, scope: string, enabled: boolean, expand: boolean) {
  const api = useLatest(request)
  const [state, setState] = useScopedState<State>(scope, { data:null, loading:true, failed:false, attempt:0 })
  const { data, loading, failed, attempt } = state
  const offset = data?.nextOffset ?? 0
  const focus = new URLSearchParams(scope).get('focus')
  const needsMore = expand && !!offset && !failed && (!focus || !data?.items.some(p => p.id === focus))
  useEffect(() => {
    if (!enabled || (!loading && !needsMore)) return
    const controller = new AbortController()
    const load = async () => {
      try {
        const page = await fetchPage(api.current, scope, offset, focus ? 7 : expand ? 80 : placePageSize, controller.signal)
        if (controller.signal.aborted) return
        setState(old => {
          const prev = old.data?.items ?? []
          const items = [...new Map([...prev, ...page.items].map(item => [item.id,item])).values()]
          const regions = old.data?.regions.length ? old.data.regions : page.regions
          const nextOffset = items.length > prev.length ? page.nextOffset : null
          return { ...old, loading:false, failed:false, data:{ ...page, items, regions, nextOffset } }
        })
      } catch {
        if (!controller.signal.aborted) setState(old => ({...old, loading:false, failed:true}))
      }
    }
    const timer = !offset && !attempt && new URLSearchParams(scope).get('q') ? window.setTimeout(load,250) : undefined
    if (timer === undefined) void load()
    return () => { controller.abort(); window.clearTimeout(timer) }
  }, [api,scope,enabled,loading,needsMore,expand,focus,offset,attempt,setState])
  const load = () => setState(old => ({...old,loading:true,failed:false,attempt:old.attempt+1}))
  return {data, loading:loading || needsMore, failed, load}
}

export function usePlacePage(request: ApiRequest, filters: Filters, placeId: string | null, expand: boolean) {
  const params = new URLSearchParams({sort:'discover',paged:'1',q:filters.query})
  if (filters.category) params.set('category',filters.category)
  if (filters.province) params.set('province',filters.province)
  if (filters.saved) params.set('saved','1')
  const scope = params.toString()
  const [count,setCount] = useScopedState(scope,placePageSize)
  const base = 'sort=discover&paged=1&q='
  const initial = usePage(request, base, !placeId && scope === base, expand)
  const complete = !!initial.data && !initial.data.nextOffset
  const local = scope === base || (complete && !filters.query)
  const filtered = usePage(request, scope, !placeId && !local, expand)
  const list = local ? initial : filtered
  const detail = usePage(request, new URLSearchParams({sort:'discover',paged:'1',focus:placeId ?? ''}).toString(), !!placeId && !complete, true)
  const result = placeId ? complete ? initial : detail : list
  return {...result, regions: result.data?.regions ?? initial.data?.regions ?? [], count, more: () => {
    if (list.data?.nextOffset && count >= list.data.items.length) list.load()
    setCount(old => old + placePageSize)
  }}
}
