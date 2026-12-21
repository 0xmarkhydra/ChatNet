import type { MediaAttachment } from '../../../shared/utils/media'

export type ExplorePerson = { id: number; username: string; displayName: string; online: boolean; reason?: string; mutualGroups?: number }
export type ExplorePost = { likes?: number; liked?: boolean; commentCount?: number; place?: import('@/shared/api/places').PlaceLabel; topics?: string[]; createdAt?: string; id: number; author: string; authorDisplayName?: string; content: string; visibility: 'public'; distanceMeters: number; attachments?: MediaAttachment[] }
import type { ApiRequest } from '../../../shared/types/api'

export type PublicCommunity = {
  id: number
  name: string
  description: string
  topic: string
  visibility: 'public' | 'private'
  role?: 'owner' | 'admin' | 'member'
  pending?: boolean
  approval?: boolean
  memberCount: number
}

export class DiscoveryError extends Error {
  constructor(readonly status: number) { super('Discovery request failed') }
}

export function discoveryErrorKey(status: number) {
  if (status === 401 || status === 403) return 'discover.requestDenied'
  if (status === 404 || status === 405) return 'discover.serviceMissing'
  if (status === 429) return 'discover.slowDown'
  return null
}

export function listExploreCommunities(request: ApiRequest, signal: AbortSignal, q = '', before = 0, topic = '') {
  return request('/api/groups/public?limit=30&suggested=1&facets=1&q=' + encodeURIComponent(q) + (topic ? '&topic=' + encodeURIComponent(topic) : '') + (before ? '&before=' + before : ''), { signal,cache:'no-store' })
}

export function joinExploreCommunity(request: ApiRequest, id: number) {
  return request('/api/groups/' + id + '/join', { method: 'POST' })
}

export function stopNearbyPresence(request: ApiRequest, options?: Pick<RequestInit, 'keepalive'>) {
  return request('/api/users/nearby', { method: 'DELETE', ...options })
}

export const EXPLORE_POST_PAGE_SIZE = 15

export async function listExplorePeople(request: ApiRequest, signal: AbortSignal): Promise<ExplorePerson[]> {
  const response = await request('/api/users/suggestions', { signal, cache: 'no-store' })
  if (!response.ok) throw new DiscoveryError(response.status)
  const data: unknown = await response.json()
  if (!Array.isArray(data)) throw new Error('Dữ liệu người dùng không hợp lệ.')
  return data.filter(user => user && Number.isSafeInteger(user.id) && typeof user.username === 'string')
    .map(user => ({ ...user, displayName: typeof user.displayName === 'string' ? user.displayName : user.username, online: user.online === true }))
}

export type ExplorePostCursor = { distanceMeters: number; id: number }
export type ExplorePostLocation = { latitude: number; longitude: number }
export type ExplorePostPage = { posts: ExplorePost[]; nextCursor: ExplorePostCursor | null }

export async function listExplorePosts(request: ApiRequest, signal: AbortSignal, location: ExplorePostLocation, radiusKm: number, cursor: ExplorePostCursor | null, query = ''): Promise<ExplorePostPage> {
  const response = await request('/api/posts/nearby', {
    method: 'POST', signal, cache: 'no-store',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ ...location, radiusKm, limit: EXPLORE_POST_PAGE_SIZE, ...(query ? {q:query} : {}), ...(cursor ? { cursor } : {}) }),
  })
  if (!response.ok) throw new DiscoveryError(response.status)
  const data = await response.json() as ExplorePostPage
  if (!data || !Array.isArray(data.posts) || (data.nextCursor !== null &&
    (!data.nextCursor || !Number.isSafeInteger(data.nextCursor.id) || data.nextCursor.id < 1 ||
      !Number.isSafeInteger(data.nextCursor.distanceMeters) || data.nextCursor.distanceMeters < 0 ||
      data.nextCursor.distanceMeters > radiusKm * 1000))) throw new Error('Dữ liệu bài viết gần đây không hợp lệ.')
  return { posts: data.posts.filter(post => post && Number.isSafeInteger(post.id) && post.id > 0 &&
    post.visibility === 'public' && typeof post.author === 'string' && typeof post.content === 'string' &&
    Number.isSafeInteger(post.distanceMeters) && post.distanceMeters >= 0 && post.distanceMeters <= radiusKm * 1000), nextCursor: data.nextCursor }
}
