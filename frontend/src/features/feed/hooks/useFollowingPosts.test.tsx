// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, expect, it, vi } from 'vitest'
import { useFollowingPosts } from './useFollowingPosts'
import { FEED_PAGE_SIZE } from '../types'
import type { ApiRequest } from '../../../shared/types/api'

const page = (top: number) => Array.from({ length: FEED_PAGE_SIZE }, (_, i) => top - i)
const response = (ids: number[]) => Response.json(ids.map(id => ({ id, content: String(id) })))
const beforeOf = (path: string) => new URL('https://fixture.invalid' + path).searchParams.get('before')

function mount(request: ApiRequest) {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const root = createRoot(document.createElement('div'))
  let current!: ReturnType<typeof useFollowingPosts>
  function Probe({ sessionId, enabled }: { sessionId: string; enabled: boolean }) {
    current = useFollowingPosts({ sessionId, enabled, request })
    return null
  }
  return {
    get current() { return current },
    render: (sessionId = 'A', enabled = true) => act(async () => root.render(<Probe sessionId={sessionId} enabled={enabled} />)),
    close: () => act(async () => root.unmount()),
  }
}

afterEach(() => vi.unstubAllGlobals())

it('retries the same raw cursor after all visible posts are removed', async () => {
  const calls: Array<string | null> = []
  let failed = false
  const h = mount(async path => {
    const before = beforeOf(path); calls.push(before)
    if (before && !failed) { failed = true; return new Response(null, { status: 503 }) }
    return response(before ? [15, 14] : page(30))
  })
  try {
    await h.render()
    await act(async () => { for (const id of page(30)) h.current.removePost(id) })
    expect(h.current.posts).toEqual([])
    expect(h.current.hasMore).toBe(true)
    await act(async () => h.current.loadMore())
    expect(h.current.error).not.toBe('')
    await act(async () => h.current.loadMore())
    expect(calls).toEqual([null, '16', '16'])
    expect(h.current.posts.map(post => post.id)).toEqual([15, 14])
    expect(h.current.hasMore).toBe(false)
  } finally { await h.close() }
})

it('deduplicates head pages, advances duplicate-only pages and stops a repeated cursor', async () => {
  const calls: Array<string | null> = []
  const h = mount(async path => {
    const before = beforeOf(path); calls.push(before)
    return response(before === '20' ? [...Array(14).fill(18), 17]
      : before === '17' ? [...Array(14).fill(16), 17]
      : [...page(30).slice(0, 14), 20])
  })
  try {
    await h.render()
    expect(h.current.posts.map(post => post.id)).toEqual(page(30).slice(0, 14))
    await act(async () => h.current.loadMore())
    expect(h.current.hasMore).toBe(true)
    await act(async () => h.current.loadMore())
    expect(h.current.hasMore).toBe(false)
    await act(async () => h.current.loadMore())
    expect(calls).toEqual([null, '20', '17'])
    expect(h.current.posts.map(post => post.id)).toEqual(page(30))
  } finally { await h.close() }
})

it('preserves cursor across tab changes and replaces it on explicit refresh', async () => {
  const calls: Array<string | null> = []
  let heads = 0
  const h = mount(async path => {
    const before = beforeOf(path); calls.push(before)
    if (!before) return response(page(heads++ === 0 ? 45 : 80))
    return response(before === '31' ? page(30) : before === '16' ? [15] : before === '66' ? [65] : [])
  })
  try {
    await h.render()
    await act(async () => h.current.loadMore())
    await act(async () => { for (const post of h.current.posts.slice(1)) h.current.removePost(post.id) })
    await h.render('A', false)
    await h.render('A')
    await act(async () => h.current.loadMore())
    expect(calls).toEqual([null, '31', '16'])
    expect(h.current.posts.map(post => post.id)).toEqual([45, 15])
    await act(async () => h.current.refresh())
    expect(h.current.posts.map(post => post.id)).toEqual(page(80))
    await act(async () => h.current.loadMore())
    expect(calls).toEqual([null, '31', '16', null, '66'])
  } finally { await h.close() }
})

it('abandons pending pages when a session changes and cannot restore an old visit on A-B-A', async () => {
  const calls: Array<string | null> = []
  let heads = 0
  let deliver: ((value: Response) => void) | undefined
  let signal: AbortSignal | null | undefined
  const h = mount((path, init) => {
    const before = beforeOf(path); calls.push(before)
    if (before) { signal = init?.signal; return new Promise(resolve => { deliver = resolve }) }
    return Promise.resolve(response(page([30, 60, 90][heads++] ?? 90)))
  })
  try {
    await h.render()
    await act(async () => { void h.current.loadMore() })
    expect(h.current.loadingMore).toBe(true)
    await h.render('B', false)
    expect(signal?.aborted).toBe(true)
    expect(h.current.posts).toEqual([])
    expect(h.current.hasMore).toBe(false)
    await h.render('A')
    await act(async () => { deliver?.(response([15])); await Promise.resolve() })
    expect(h.current.posts.map(post => post.id)).toEqual(page(60))
    expect(calls).toEqual([null, '16', null])
  } finally { await h.close() }
})

it('clears accepted cursor and data on hidden preference refresh', async () => {
  const calls: Array<string | null> = []
  let heads = 0
  const h = mount(async path => {
    const before = beforeOf(path); calls.push(before)
    return response(before ? [65] : page(heads++ === 0 ? 30 : 80))
  })
  try {
    await h.render()
    await h.render('A', false)
    await act(async () => h.current.refresh(true))
    expect(h.current.posts).toEqual([])
    expect(h.current.hasMore).toBe(false)
    await h.render('A')
    await act(async () => h.current.loadMore())
    expect(calls).toEqual([null, null, '66'])
    expect(h.current.posts.map(post => post.id)).toEqual([...page(80), 65])
  } finally { await h.close() }
})

it('rejects an invalid ID page while retaining the accepted cursor for retry', async () => {
  const calls: Array<string | null> = []
  let invalid = true
  const h = mount(async path => {
    const before = beforeOf(path); calls.push(before)
    if (!before) return response(page(30))
    if (invalid) { invalid = false; return response([0, 15]) }
    return response([15])
  })
  try {
    await h.render()
    await act(async () => h.current.loadMore())
    expect(h.current.error).not.toBe('')
    expect(h.current.posts.map(post => post.id)).toEqual(page(30))
    await act(async () => h.current.loadMore())
    expect(calls).toEqual([null, '16', '16'])
    expect(h.current.posts.map(post => post.id)).toEqual([...page(30), 15])
  } finally { await h.close() }
})
