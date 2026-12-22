import type { ApiRequest } from '@/shared/types/api'

export type Topic = { key: string; name: string; postCount: number; authorCount: number }

export async function suggestTopics(request: ApiRequest, term: string, signal: AbortSignal): Promise<Topic[]> {
  const response = await request('/api/feed/topics?suggest=1&limit=10&q=' + encodeURIComponent(term), { signal, cache: 'no-store' })
  if (!response.ok) throw Error('Topic suggestions unavailable')
  const items = await response.json()
  return Array.isArray(items) ? items.filter(item => typeof item?.key === 'string' && typeof item.name === 'string') : []
}

export function requestInterests(request: ApiRequest, signal: AbortSignal) {
  return request('/api/feed/topics/onboarding', { signal, cache: 'no-store' })
}

export function saveInterests(request: ApiRequest, keys: string[]) {
  return request('/api/feed/topics/onboarding', {
    method: 'PUT', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ keys }),
  })
}
