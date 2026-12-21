// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, expect, it, vi } from 'vitest'
import { useNearbyPosts } from './useNearbyPosts'
import { getCurrentPositionSmart } from '../../../shared/lib/geolocation'

vi.mock('../../../shared/lib/geolocation', () => ({
  getCurrentPositionSmart: vi.fn(async () => ({ coords: { latitude: 21, longitude: 105 } })),
  geolocationErrorMessage: vi.fn(async () => 'Location denied'),
}))
vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
afterEach(() => vi.clearAllMocks())

const post = (id: number, distanceMeters: number, visibility = 'public') => ({
  id, distanceMeters, visibility, author: 'linh', content: 'Travel', createdAt: '2026-12-15', likes: 2, liked: true, comments: [],
})

it('automatically loads only public posts within 10 km and pages using the distance cursor', async () => {
  const root = createRoot(document.createElement('div'))
  const cursor = { id: 1, distanceMeters: 9900 }
  const request = vi.fn(async (_path: string, init?: RequestInit) => {
    const body = JSON.parse(String(init?.body))
    return { ok: true, json: async () => body.cursor
      ? { posts: [post(1, 9900), post(4, 10000)], nextCursor: null }
      : { posts: [post(1, 9900), post(2, 10001), post(3, 1, 'private')], nextCursor: cursor } } as Response
  })
  let state!: ReturnType<typeof useNearbyPosts>
  function Probe({ enabled }: { enabled: boolean }) {
    state = useNearbyPosts({ sessionId: 'session-a', enabled, request })
    return null
  }
  try {
    await act(async () => root.render(<Probe enabled={false} />))
    expect(getCurrentPositionSmart).not.toHaveBeenCalled()
    await act(async () => root.render(<Probe enabled />))
    expect(JSON.parse(String(request.mock.calls[0]?.[1]?.body))).toMatchObject({ radiusKm: 10, latitude: 21, longitude: 105 })
    expect(state.posts.map(p => p.id)).toEqual([1])
    expect(state.posts[0]).toMatchObject({ liked: true, likes: 2 })
    await act(async () => state.loadMore())
    expect(JSON.parse(String(request.mock.calls[1]?.[1]?.body))).toMatchObject({ radiusKm: 10, cursor })
    expect(state.posts.map(p => p.id)).toEqual([1, 4])
    expect(state.hasMore).toBe(false)
    await act(async () => state.patchPost(1, p => ({ ...p, liked: false, likes: 1 })))
    expect(state.posts[0]).toMatchObject({ liked: false, likes: 1 })
    await act(async () => state.removePost(4))
    expect(state.posts.map(p => p.id)).toEqual([1])
  } finally { await act(async () => root.unmount()) }
})
