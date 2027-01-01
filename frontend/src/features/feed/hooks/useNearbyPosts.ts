import { useEffect, useRef, useState } from 'react'
import { useScopedState } from '../../../shared/hooks/useScopedState'
import { useLatest } from '../../../shared/hooks/useLatest'
import type { ApiRequest } from '../../../shared/types/api'
import { getCurrentPositionSmart, geolocationErrorMessage } from '../../../shared/lib/geolocation'
import { FEED_PAGE_SIZE, type Post } from '../types'
import { appendUniquePosts } from '../utils/feedRequestState'

export const NEARBY_FEED_RADIUS_KM = 10
type Location = { latitude: number; longitude: number }
type Cursor = { distanceMeters: number; id: number }
type State = {
  posts: Post[]
  cursor: Cursor | null
  loaded: boolean
  loadingMore: boolean
  error: string
}
const empty: State = { posts: [], cursor: null, loaded: false, loadingMore: false, error: '' }

async function requestPage(request: ApiRequest, signal: AbortSignal, location: Location, query: string, cursor: Cursor | null) {
  const response = await request('/api/posts/nearby', {
    method: 'POST', signal, cache: 'no-store', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ ...location, radiusKm: NEARBY_FEED_RADIUS_KM, limit: FEED_PAGE_SIZE, ...(query ? { q: query } : {}), ...(cursor ? { cursor } : {}) }),
  })
  if (!response.ok) throw new Error('Không thể tải bài viết quanh bạn.')
  const data = await response.json() as { posts: (Post & { distanceMeters: number })[]; nextCursor: Cursor | null }
  const validDistance = (distance: number) => Number.isSafeInteger(distance) && distance >= 0 && distance <= NEARBY_FEED_RADIUS_KM * 1000
  if (!data || !Array.isArray(data.posts) || (data.nextCursor !== null && (!data.nextCursor || !Number.isSafeInteger(data.nextCursor.id) || data.nextCursor.id <= 0 || !validDistance(data.nextCursor.distanceMeters)))) throw new Error('Dữ liệu bài viết không hợp lệ.')
  // The backend orders distance ASC, then ID DESC for posts at the same distance.
  const next = data.nextCursor
  const advances = next && (!cursor || next.distanceMeters > cursor.distanceMeters ||
    (next.distanceMeters === cursor.distanceMeters && next.id < cursor.id))
  return { posts: data.posts.filter(post => post && post.visibility === 'public' && Number.isSafeInteger(post.id) && post.id > 0 && typeof post.author === 'string' && typeof post.content === 'string' && typeof post.createdAt === 'string' && typeof post.likes === 'number' && typeof post.liked === 'boolean' && Array.isArray(post.comments) && validDistance(post.distanceMeters)), cursor: advances ? next : null }
}

export function useNearbyPosts({ sessionId, enabled, request, query = '' }: { sessionId?: string; enabled: boolean; request: ApiRequest; query?: string }) {
  const keyword = query.trim()
  const [version, setVersion] = useState(0)
  const scope = JSON.stringify([sessionId, enabled, keyword, version])
  const [state, setState] = useScopedState(scope, empty)
  const requestRef = useLatest(request)
  const active = useRef<AbortController | null>(null)
  const paging = useRef<AbortController | null>(null)
  const location = useRef<Location | null>(null)
  useEffect(() => {
    if (!enabled || !sessionId) return
    const controller = new AbortController()
    active.current = controller
    location.current = null
    void (async () => {
      let coords: GeolocationCoordinates
      try {
        const position = await getCurrentPositionSmart()
        coords = position.coords
        if (!Number.isFinite(coords.latitude) || Math.abs(coords.latitude) > 90 || !Number.isFinite(coords.longitude) || Math.abs(coords.longitude) > 180) throw new Error('Tọa độ không hợp lệ.')
      } catch (error) {
        const message = await geolocationErrorMessage(error)
        if (!controller.signal.aborted) setState({ ...empty, loaded: true, error: message })
        return
      }
      if (controller.signal.aborted) return
      const point = { latitude: coords.latitude, longitude: coords.longitude }
      location.current = point
      try {
        const page = await requestPage(requestRef.current, controller.signal, point, keyword, null)
        if (!controller.signal.aborted) setState({ ...empty, ...page, posts: appendUniquePosts([], page.posts), loaded: true })
      } catch {
        if (!controller.signal.aborted) setState({ ...empty, loaded: true, error: 'Không thể tải bài viết quanh bạn.' })
      }
    })()
    return () => {
      controller.abort()
      paging.current?.abort()
      paging.current = null
      active.current = null
      location.current = null
    }
  }, [enabled, sessionId, keyword, version, requestRef, setState])

  async function loadMore() {
    if (!enabled || !state.loaded || !state.cursor || !location.current || paging.current) return
    const controller = new AbortController()
    paging.current = controller
    setState(previous => ({ ...previous, loadingMore: true, error: '' }))
    try {
      const page = await requestPage(requestRef.current, controller.signal, location.current, keyword, state.cursor)
      if (!controller.signal.aborted) setState(previous => ({ ...previous, posts: appendUniquePosts(previous.posts, page.posts), cursor: page.cursor, loadingMore: false, error: '' }))
    } catch {
      if (!controller.signal.aborted) setState(previous => ({ ...previous, loadingMore: false, error: 'Không thể tải thêm bài viết.' }))
    } finally {
      if (paging.current === controller) paging.current = null
    }
  }
  function refresh() {
    active.current?.abort()
    paging.current?.abort()
    setVersion(value => value + 1)
  }
  function patchPost(id: number, update: (post: Post) => Post) {
    setState(previous => ({ ...previous, posts: previous.posts.map(post => post.id === id ? update(post) : post).filter(post => post.visibility === 'public') }))
  }
  return {
    posts: state.posts,
    loading: enabled && !state.loaded,
    loadingMore: state.loadingMore,
    hasMore: Boolean(state.cursor),
    error: state.error,
    loadMore, refresh, patchPost,
    syncPost: (post: Post) => patchPost(post.id, () => post),
    removePost: (id: number) => setState(previous => ({ ...previous, posts: previous.posts.filter(post => post.id !== id) })),
  }
}
