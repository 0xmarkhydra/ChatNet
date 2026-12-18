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
}
export const placeUrl = (id: string) => '/discover?' + new URLSearchParams({tab: 'places', place: id})

export async function requestPlaces(request: ApiRequest, query: string, signal: AbortSignal, limit = 80, savedOnly = false) {
  const params = new URLSearchParams({ q: query.trim(), limit: String(limit) })
  if (savedOnly) params.set('saved', '1')
  const response = await request('/api/feed/places?' + params, { signal, cache: 'no-store' })
  if (!response.ok) throw Error('Could not load places')
  const data: unknown = await response.json()
  if (!Array.isArray(data)) throw Error('Invalid place list')
  return data.filter((p): p is Place => typeof p?.id === 'string' && typeof p.name === 'string' &&
    Number.isFinite(p.latitude) && Number.isFinite(p.longitude) && ['area','province','poi'].includes(p.kind))
}
