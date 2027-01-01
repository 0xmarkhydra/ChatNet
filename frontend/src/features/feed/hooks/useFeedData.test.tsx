// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { useFeedData } from './useFeedData'
import type { ApiRequest } from '../../../shared/types/api'
import type { Session } from '../../../shared/types/session'
import type { Post } from '../types'

vi.mock('./useFeedStories', () => ({
  useFeedStories: () => ({ stories: [], setStories: vi.fn(), refreshStories: vi.fn(), storyLoadState: 'ready' }),
}))

const post = (id: number, saved = true) => ({ id, saved, author: 'fixture', content: 'post ' + id }) as Post
const page = (top: number) => Array.from({ length: 15 }, (_, i) => top - i)
const response = (ids: number[]) => Response.json(ids.map(id => post(id)))
const beforeOf = (path: string) => new URL('https://fixture.invalid' + path).searchParams.get('before')
const session = (id: string): Session => ({
  sessionId: id, token: 'fixture', user: { id: id === 'A' ? 1 : 2, email: '', username: id, displayName: id },
})

function mount(request: ApiRequest) {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const root = createRoot(document.createElement('div'))
  const sessionRef = { current: session('A') as Session | null }
  const actionLocks = { current: new Set<string>() }
  const setStatus = vi.fn(), setNotice = vi.fn(), setActivePostId = vi.fn()
  let latest!: ReturnType<typeof useFeedData>
  function Probe({ value }: { value: Session | null }) {
    latest = useFeedData({ session: value, sessionRef, apiFetch: request, setStatus, setNotice, actionLocks, setActivePostId })
    return null
  }
  return {
    get current() { return latest },
    render: (value: Session | null = session('A')) => {
      sessionRef.current = value
      return act(async () => root.render(<Probe value={value} />))
    },
    close: () => act(async () => root.unmount()),
  }
}

afterEach(() => { vi.restoreAllMocks(); vi.unstubAllGlobals() })

describe('saved feed pagination', () => {
  it('keeps the raw cursor after all accepted posts are unsaved, and retries the same page', async () => {
    const calls: Array<string | null> = []
    let failed = false
    const h = mount(async path => {
      const before = beforeOf(path); calls.push(before)
      if (before && !failed) { failed = true; return new Response(null, { status: 503 }) }
      return response(before ? [15, 14] : page(30))
    })
    try {
      await h.render()
      await act(async () => h.current.loadSavedPosts())
      await act(async () => { for (const id of page(30)) h.current.syncFeedPost(post(id, false)) })
      expect(h.current.savedPosts).toEqual([])
      await act(async () => h.current.loadSavedPosts(true))
      expect(h.current.savedPagingError).toBe(true)
      await act(async () => h.current.loadSavedPosts(true))
      expect(calls).toEqual([null, '16', '16'])
      expect(h.current.savedPosts.map(p => p.id)).toEqual([15, 14])
      expect(h.current.hasMoreSavedPosts).toBe(false)
    } finally { await h.close() }
  })

  it('uses the raw tail, continues duplicate-only pages and stops repeated cursors', async () => {
    const calls: Array<string | null> = []
    const h = mount(async path => {
      const before = beforeOf(path); calls.push(before)
      return response(before === '20' ? [...Array(14).fill(18), 17]
        : before === '17' ? [...Array(14).fill(16), 17]
        : [...page(30).slice(0, 14), 20])
    })
    try {
      await h.render()
      await act(async () => h.current.loadSavedPosts())
      expect(h.current.savedPosts.map(p => p.id)).toEqual(page(30).slice(0, 14))
      await act(async () => h.current.loadSavedPosts(true))
      expect(h.current.hasMoreSavedPosts).toBe(true)
      await act(async () => h.current.loadSavedPosts(true))
      expect(h.current.hasMoreSavedPosts).toBe(false)
      await act(async () => h.current.loadSavedPosts(true))
      expect(calls).toEqual([null, '20', '17'])
      expect(h.current.savedPosts.map(p => p.id)).toEqual(page(30))
    } finally { await h.close() }
  })

  it('keeps a paged cursor on head reopen, and replaces it on explicit refresh', async () => {
    let now = 100_000
    vi.spyOn(Date, 'now').mockImplementation(() => now)
    const calls: Array<string | null> = []
    let heads = 0
    const h = mount(async path => {
      const before = beforeOf(path); calls.push(before)
      if (!before) return response(page([45, 99, 80][heads++] ?? 80))
      if (before === '31') return response(page(30))
      if (before === '16') return response([15])
      if (before === '66') return response([65])
      return response([])
    })
    try {
      await h.render()
      await act(async () => h.current.loadSavedPosts())
      await act(async () => h.current.loadSavedPosts(true))
      await act(async () => h.current.setSavedPosts([post(45)]))
      now += 16_000
      await act(async () => h.current.loadSavedPosts())
      await act(async () => h.current.loadSavedPosts(true))
      expect(calls).toEqual([null, '31', null, '16'])
      expect(h.current.savedPosts.some(p => p.id === 15)).toBe(true)
      await act(async () => h.current.loadSavedPosts(false, 'refresh'))
      expect(h.current.savedPosts.map(p => p.id)).toEqual(page(80))
      await act(async () => h.current.loadSavedPosts(true))
      expect(calls).toEqual([null, '31', null, '16', null, '66'])
      expect(h.current.savedPosts.map(p => p.id)).toEqual([...page(80), 65])
    } finally { await h.close() }
  })

  it('resets saved state across account visits and ignores an old page after A-B-A', async () => {
    let deliver: ((value: Response) => void) | undefined
    const calls: Array<string | null> = []
    let heads = 0
    const h = mount(path => {
      const before = beforeOf(path); calls.push(before)
      if (before) return new Promise(resolve => { deliver = resolve })
      return Promise.resolve(response(page(heads++ === 0 ? 30 : 60)))
    })
    try {
      await h.render(session('A'))
      await act(async () => h.current.loadSavedPosts())
      await act(async () => { void h.current.loadSavedPosts(true) })
      expect(h.current.savedPostsBusy).toBe(true)
      await h.render(session('B'))
      expect(h.current.savedPosts).toEqual([])
      expect(h.current.hasMoreSavedPosts).toBe(false)
      expect(h.current.savedPostsBusy).toBe(false)
      await act(async () => h.current.loadSavedPosts(true))
      await h.render(session('A'))
      await act(async () => { deliver?.(response([15])); await Promise.resolve() })
      expect(h.current.savedPosts).toEqual([])
      await act(async () => h.current.loadSavedPosts())
      expect(calls).toEqual([null, '16', null])
      expect(h.current.savedPosts.map(p => p.id)).toEqual(page(60))
    } finally { await h.close() }
  })
})

const ranked = (ids: number[], nextCursor?: string) =>
  Response.json({ posts: ids.map(id => post(id)), nextCursor })
const cursorOf = (path: string) => new URL('https://fixture.invalid' + path).searchParams.get('cursor')

describe('ranked home feed pagination', () => {
  it('deduplicates the head, allows duplicate-only progress and stops a repeated opaque cursor', async () => {
    const calls: Array<string | null> = []
    const h = mount(async path => {
      const cursor = cursorOf(path); calls.push(cursor)
      return cursor === 'first' ? ranked([10, 9], 'second')
        : cursor === 'second' ? ranked([8], 'second') : ranked([10, 9, 10], 'first')
    })
    try {
      await h.render()
      await act(async () => h.current.refreshPosts())
      expect(h.current.posts.map(p => p.id)).toEqual([10, 9])
      await act(async () => h.current.loadMorePosts())
      expect(h.current.hasMorePosts).toBe(true)
      expect(h.current.posts.map(p => p.id)).toEqual([10, 9])
      await act(async () => h.current.loadMorePosts())
      expect(h.current.hasMorePosts).toBe(false)
      await act(async () => h.current.loadMorePosts())
      expect(calls).toEqual([null, 'first', 'second'])
      expect(h.current.posts.map(p => p.id)).toEqual([10, 9, 8])
    } finally { await h.close() }
  })

  it('retains the paged tail on same-head refresh and resets it on explicit replacement', async () => {
    const calls: Array<string | null> = []
    let heads = 0
    const h = mount(async path => {
      const cursor = cursorOf(path); calls.push(cursor)
      if (!cursor) return [ranked([10, 9], 'first'), ranked([10, 9, 10], 'new-head'), ranked([30], 'replacement')][heads++] ?? ranked([])
      return cursor === 'first' ? ranked([8], 'tail') : cursor === 'tail' ? ranked([7]) : ranked([29])
    })
    try {
      await h.render()
      await act(async () => h.current.refreshPosts())
      await act(async () => h.current.loadMorePosts())
      await act(async () => h.current.refreshPosts())
      expect(h.current.posts.map(p => p.id)).toEqual([10, 9, 8])
      await act(async () => h.current.loadMorePosts())
      expect(calls).toEqual([null, 'first', null, 'tail'])
      await act(async () => h.current.refreshPosts({ replace: true }))
      expect(h.current.posts.map(p => p.id)).toEqual([30])
      await act(async () => h.current.loadMorePosts())
      expect(calls).toEqual([null, 'first', null, 'tail', null, 'replacement'])
      expect(h.current.posts.map(p => p.id)).toEqual([30, 29])
    } finally { await h.close() }
  })

  it('resets ranked posts and cursor on account visits and ignores a late head after A-B-A', async () => {
    let resolveOld: ((response: Response) => void) | undefined
    let heads = 0
    const h = mount(() => {
      if (++heads === 2) return new Promise(resolve => { resolveOld = resolve })
      return Promise.resolve(ranked([10], 'first'))
    })
    try {
      await h.render(session('A'))
      await act(async () => h.current.refreshPosts())
      await act(async () => { void h.current.refreshPosts() })
      await h.render(session('B'))
      expect(h.current.posts).toEqual([])
      expect(h.current.hasMorePosts).toBe(false)
      await h.render(session('A'))
      await act(async () => { resolveOld?.(ranked([99], 'stale')); await Promise.resolve() })
      expect(h.current.posts).toEqual([])
      expect(h.current.hasMorePosts).toBe(false)
    } finally { await h.close() }
  })

  it('does not let an old paging result end or overwrite a new account paging request', async () => {
    const pending: Array<(response: Response) => void> = []
    let heads = 0
    const h = mount(path => cursorOf(path)
      ? new Promise(resolve => { pending.push(resolve) })
      : Promise.resolve(ranked([++heads * 10], 'cursor-' + heads)))
    try {
      await h.render(session('A'))
      await act(async () => h.current.refreshPosts())
      await act(async () => { void h.current.loadMorePosts() })
      expect(h.current.postsLoadingMore).toBe(true)
      await h.render(session('B'))
      await act(async () => h.current.refreshPosts())
      await act(async () => { void h.current.loadMorePosts() })
      expect(pending).toHaveLength(2)
      expect(h.current.postsLoadingMore).toBe(true)
      await act(async () => { pending[0](ranked([9])); await Promise.resolve() })
      expect(h.current.postsLoadingMore).toBe(true)
      expect(h.current.posts.map(p => p.id)).toEqual([20])
      await act(async () => { pending[1](ranked([19])); await Promise.resolve() })
      expect(h.current.postsLoadingMore).toBe(false)
      expect(h.current.posts.map(p => p.id)).toEqual([20, 19])
    } finally { await h.close() }
  })
})

it('ranked Feed retains the same cursor on failed append and preserves reader order on refresh', async () => {
  const calls: Array<string | null> = []
  let heads = 0, attempts = 0
  const h = mount(async path => {
    const cursor = cursorOf(path); calls.push(cursor)
    if (!cursor) return heads++ === 0 ? ranked([10, 9], 'first') : ranked([9, 11, 10], 'fresh')
    if (++attempts === 1) return new Response(null, { status: 503 })
    return ranked([8])
  })
  try {
    await h.render()
    await act(async () => h.current.refreshPosts())
    await act(async () => h.current.loadMorePosts())
    expect(h.current.postsPagingError).toBe(true)
    expect(h.current.posts.map(p => p.id)).toEqual([10, 9])
    await act(async () => h.current.refreshPosts({ preserveOrder: true }))
    expect(h.current.posts.map(p => p.id)).toEqual([10, 9])
    await act(async () => h.current.loadMorePosts())
    expect(calls).toEqual([null, 'first', null, 'first'])
    expect(h.current.posts.map(p => p.id)).toEqual([10, 9, 8])
    expect(h.current.postsPagingError).toBe(false)
  } finally { await h.close() }
})

it('ranked Feed explicit replacement invalidates an in-flight append without blocking the new page', async () => {
  const pending: Array<(response: Response) => void> = []
  let heads = 0
  const h = mount(path => cursorOf(path)
    ? new Promise(resolve => { pending.push(resolve) })
    : Promise.resolve(ranked([++heads * 10], 'cursor-' + heads)))
  try {
    await h.render()
    await act(async () => h.current.refreshPosts())
    await act(async () => { void h.current.loadMorePosts() })
    await act(async () => h.current.refreshPosts({ replace: true }))
    expect(h.current.posts.map(p => p.id)).toEqual([20])
    await act(async () => { void h.current.loadMorePosts() })
    expect(pending).toHaveLength(2)
    await act(async () => { pending[0](ranked([9])); await Promise.resolve() })
    expect(h.current.postsLoadingMore).toBe(true)
    expect(h.current.posts.map(p => p.id)).toEqual([20])
    await act(async () => { pending[1](ranked([19])); await Promise.resolve() })
    expect(h.current.postsLoadingMore).toBe(false)
    expect(h.current.posts.map(p => p.id)).toEqual([20, 19])
  } finally { await h.close() }
})
