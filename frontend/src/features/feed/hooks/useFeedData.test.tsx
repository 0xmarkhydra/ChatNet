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
