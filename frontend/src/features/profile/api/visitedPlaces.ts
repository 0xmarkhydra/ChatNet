import type { ProfileRequest } from './profile'
import { TravelRequestError } from './travelPassport'

export type Visit = {
  postId: number
  label: string
  visits: number
  createdAt: string
  country: string
  province: string
  content?: string
  media: {kind: 'image' | 'video'; url: string}[]
}

const positive = (n: unknown): n is number => typeof n === 'number' && Number.isSafeInteger(n) && n > 0
function validVisit(item: Visit) {
  return item && positive(item.postId) && positive(item.visits) && typeof item.label === 'string' &&
    typeof item.createdAt === 'string' && Number.isFinite(Date.parse(item.createdAt)) &&
    typeof item.country === 'string' && /^(?:[A-Z]{2})?$/.test(item.country) &&
    typeof item.province === 'string' && /^(?:[0-9]{2})?$/.test(item.province) &&
    (item.content === undefined || typeof item.content === 'string') &&
    Array.isArray(item.media) && item.media.every(m => m && (m.kind === 'image' || m.kind === 'video') &&
      typeof m.url === 'string' && /^https?:\/\//i.test(m.url))
}

export async function readVisitedPlaces(request: ProfileRequest, signal: AbortSignal, at?: number, before?: number, term = '') {
  const params = new URLSearchParams()
  if (term) params.set('q', term)
  if (at) params.set('at', String(at))
  if (before) params.set('before', String(before))
  const path = '/api/feed/travel/me/visited' + (params.size ? '?' + params : '')
  const res = await request(path, { signal, cache: 'no-store' })
  if (!res.ok) throw new TravelRequestError(res.status)
  const data = await res.json() as {items:Visit[]; nextCursor:number|null}
  if (!Array.isArray(data?.items) || !data.items.every(validVisit) ||
      data.items.some((item, i) => item.postId >= (i ? data.items[i-1].postId : before ?? Infinity)) ||
      (data.nextCursor !== null && (!positive(data.nextCursor) || data.nextCursor !== data.items.at(-1)?.postId))) {
    throw new Error('Invalid travel history')
  }
  return data
}
