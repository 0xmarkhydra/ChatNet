import type { ApiRequest } from '../types/api'

export type PlaceLabel = { id: string; name: string }
export type Place = PlaceLabel & {
  kind: 'province' | 'area' | 'poi'
  province: string
  provinceCode: string
  latitude: number
  longitude: number
  saved: boolean
  source: string
  coverUrl?: string
  categories?: string[]
}
export const placeUrl = (id: string) => '/discover?' + new URLSearchParams({tab: 'places', place: id})

export async function requestPlaces(request: ApiRequest, query: string, signal: AbortSignal, limit?: number, order: 'catalogue' | 'discover' | boolean = 'catalogue') {
  const size = limit ?? 80
  // Reuse the same tie breaker across pages. Keep the full catalogue stable
  // for back navigation, while the small home preview can rotate per visit.
  const ranked = order === 'discover'
  const rotation = ranked && !query.trim() && limit !== undefined ? Math.floor(Math.random() * 0x100000000) : undefined
  const items = new Map<string, Place>()
  for (let offset = 0; offset <= 8000; offset += size) {
    const params = new URLSearchParams({ q: query.trim(), limit: String(size) })
    if (order === true) params.set('saved', '1')
    if (ranked) params.set('sort', 'discover')
    if (rotation !== undefined) params.set('rotation', String(rotation))
    if (offset) params.set('offset', String(offset))
    const response = await request('/api/feed/places?' + params, { signal, cache: 'no-store' })
    if (!response.ok) throw Error('Could not load places')
    const data: unknown = await response.json()
    if (!Array.isArray(data)) throw Error('Invalid place list')
    const previous = items.size
    for (const p of data) {
      if (typeof p?.id === 'string' && typeof p.name === 'string' &&
        Number.isFinite(p.latitude) && Number.isFinite(p.longitude) && ['area','province','poi'].includes(p.kind)) {
        items.set(p.id, p)
      }
    }
    // The check-in picker only needs the first few suggestions.
    if (limit !== undefined || data.length < size || items.size === previous) return [...items.values()]
    signal.throwIfAborted()
  }
  throw Error('Place catalogue exceeded paging limit')
}
