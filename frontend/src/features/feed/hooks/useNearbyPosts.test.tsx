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

type Cursor = { id: number; distanceMeters: number }
const pageResponse = (posts: ReturnType<typeof post>[], nextCursor: Cursor | null) =>
  Response.json({ posts, nextCursor })

function mount(request: (path: string, init?: RequestInit) => Promise<Response>) {
  const root = createRoot(document.createElement('div'))
  let current!: ReturnType<typeof useNearbyPosts>
  function Probe({ sessionId, query, enabled }: { sessionId: string; query: string; enabled: boolean }) {
    current = useNearbyPosts({ sessionId, enabled, query, request })
    return null
  }
  return {
    get current() { return current },
    render: (sessionId = 'A', query = '', enabled = true) => act(async () => root.render(<Probe sessionId={sessionId} query={query} enabled={enabled} />)),
    close: () => act(async () => root.unmount()),
  }
}

it('deduplicates the head, keeps advancing tie-distance cursors and stops a repeated tuple', async () => {
  const calls: Array<Cursor | undefined> = []
  const h = mount(async (_path, init) => {
    const cursor = JSON.parse(String(init?.body)).cursor as Cursor | undefined
    calls.push(cursor)
    if (!cursor) return pageResponse([post(10, 100), post(10, 100), post(99, 100, 'private')], { id: 10, distanceMeters: 100 })
    if (cursor.id === 10) return pageResponse([post(10, 100)], { id: 9, distanceMeters: 100 })
    if (cursor.id === 9) return pageResponse([post(8, 100)], { id: 20, distanceMeters: 101 })
    return pageResponse([post(20, 101)], cursor)
  })
  try {
    await h.render()
    expect(h.current.posts.map(p => p.id)).toEqual([10])
    await act(async () => h.current.loadMore())
    expect(h.current.posts.map(p => p.id)).toEqual([10])
    expect(h.current.hasMore).toBe(true)
    await act(async () => h.current.loadMore())
    expect(h.current.hasMore).toBe(true)
    await act(async () => h.current.loadMore())
    expect(h.current.hasMore).toBe(false)
    await act(async () => h.current.loadMore())
    expect(calls).toEqual([undefined, { id: 10, distanceMeters: 100 }, { id: 9, distanceMeters: 100 }, { id: 20, distanceMeters: 101 }])
    expect(h.current.posts.map(p => p.id)).toEqual([10, 8, 20])
  } finally { await h.close() }
})

it.each([{ id: 1, distanceMeters: 99 }, { id: 11, distanceMeters: 100 }])(
  'stops a cursor moving backwards ($distanceMeters, $id)', async nextCursor => {
    const calls: Array<Cursor | undefined> = []
    const h = mount(async (_path, init) => {
      const cursor = JSON.parse(String(init?.body)).cursor as Cursor | undefined
      calls.push(cursor)
      return cursor ? pageResponse([post(9, 100)], nextCursor) : pageResponse([post(10, 100)], { id: 10, distanceMeters: 100 })
    })
    try {
      await h.render()
      await act(async () => h.current.loadMore())
      expect(h.current.hasMore).toBe(false)
      await act(async () => h.current.loadMore())
      expect(calls).toEqual([undefined, { id: 10, distanceMeters: 100 }])
    } finally { await h.close() }
  },
)

it('retains the accepted distance cursor across removals, failed requests and malformed cursors', async () => {
  const calls: Array<Cursor | undefined> = []
  const initial = { id: 10, distanceMeters: 100 }
  const h = mount(async (_path, init) => {
    const cursor = JSON.parse(String(init?.body)).cursor as Cursor | undefined
    calls.push(cursor)
    if (!cursor) return pageResponse([post(10, 100)], initial)
    if (calls.length === 2) return new Response(null, { status: 503 })
    if (calls.length === 3) return pageResponse([post(9, 101)], { id: 0, distanceMeters: 101 })
    return pageResponse([post(9, 101), post(4, 102, 'private')], null)
  })
  try {
    await h.render()
    await act(async () => h.current.removePost(10))
    expect(h.current.posts).toEqual([])
    await act(async () => h.current.loadMore())
    expect(h.current.error).not.toBe('')
    await act(async () => h.current.loadMore())
    expect(h.current.error).not.toBe('')
    expect(h.current.posts).toEqual([])
    await act(async () => h.current.loadMore())
    expect(calls).toEqual([undefined, initial, initial, initial])
    expect(h.current.posts.map(p => p.id)).toEqual([9])
    expect(h.current.hasMore).toBe(false)
  } finally { await h.close() }
})

it('aborts a delayed page when the account or query changes and ignores the old response', async () => {
  let deliver: ((response: Response) => void) | undefined
  let oldSignal: AbortSignal | null | undefined
  let heads = 0
  const h = mount((_path, init) => {
    const cursor = JSON.parse(String(init?.body)).cursor as Cursor | undefined
    if (cursor) {
      oldSignal = init?.signal
      return new Promise(resolve => { deliver = resolve })
    }
    const id = ++heads * 10
    return Promise.resolve(pageResponse([post(id, 100)], { id, distanceMeters: 100 }))
  })
  try {
    await h.render('A', 'a')
    await act(async () => { void h.current.loadMore() })
    await h.render('B', 'b')
    expect(oldSignal?.aborted).toBe(true)
    await h.render('A', 'a')
    await act(async () => { deliver?.(pageResponse([post(9, 100)], null)); await Promise.resolve() })
    expect(h.current.posts.map(p => p.id)).toEqual([30])
    expect(h.current.hasMore).toBe(true)
  } finally { await h.close() }
})
