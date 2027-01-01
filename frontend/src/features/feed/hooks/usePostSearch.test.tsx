// @vitest-environment jsdom
import { act, useLayoutEffect } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { usePostSearch } from './usePostSearch'
import { useFollowingPosts } from './useFollowingPosts'
import type { Post } from '../types'

afterEach(() => vi.useRealTimers())

describe('post search pagination lifecycle', () => {
  it('deduplicates the first page and continues a duplicate-only advancing page', async () => {
    vi.useFakeTimers()
    const actEnvironment = globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }
    const previousAct = actEnvironment.IS_REACT_ACT_ENVIRONMENT
    actEnvironment.IS_REACT_ACT_ENVIRONMENT = true
    const root = createRoot(document.createElement('div'))
    const cursors: Array<string | null> = []
    const request = async (path: string) => {
      const before = new URL('https://example.test' + path).searchParams.get('before')
      cursors.push(before)
      // Synthetic overlap: the raw tail differs from the deduplicated list.
      const ids = before === '9' ? [8, 7, 7, 7, 7] : before === '7' ? [6, 5] : [10, 9, 8, 7, 9]
      return Response.json(ids.map(id => ({ id })))
    }
    const latest: { current?: ReturnType<typeof usePostSearch> } = {}
    function Probe() {
      const result = usePostSearch({ query: 'beach', scope: 'all', enabled: true, sessionId: 'sid', request })
      useLayoutEffect(() => { latest.current = result })
      return null
    }
    try {
      await act(async () => root.render(<Probe />))
      await act(async () => { await vi.advanceTimersByTimeAsync(500) })
      expect(latest.current?.posts.map(post => post.id)).toEqual([10, 9, 8, 7])
      await act(async () => { await latest.current?.loadMore() })
      expect(latest.current?.posts.map(post => post.id)).toEqual([10, 9, 8, 7])
      expect(latest.current?.hasMore).toBe(true)
      await act(async () => { await latest.current?.loadMore() })
      expect(cursors).toEqual([null, '9', '7'])
      expect(latest.current?.posts.map(post => post.id)).toEqual([10, 9, 8, 7, 6, 5])
      expect(latest.current?.hasMore).toBe(false)
    } finally {
      await act(async () => root.unmount())
      actEnvironment.IS_REACT_ACT_ENVIRONMENT = previousAct
    }
  })

  it.each([6, 7])('stops a full page whose raw cursor does not decrease (%s)', async tail => {
    vi.useFakeTimers()
    const actEnvironment = globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }
    const previousAct = actEnvironment.IS_REACT_ACT_ENVIRONMENT
    actEnvironment.IS_REACT_ACT_ENVIRONMENT = true
    const root = createRoot(document.createElement('div'))
    const requests: Array<[string | null, string | null]> = []
    const request = async (path: string) => {
      const params = new URL('https://example.test' + path).searchParams
      const query = params.get('q')
      const before = params.get('before')
      requests.push([query, before])
      const ids = query === 'other' ? [20] : before ? [5, 5, 5, 5, tail] : [10, 9, 8, 7, 6]
      return Response.json(ids.map(id => ({ id })))
    }
    const latest: { current?: ReturnType<typeof usePostSearch> } = {}
    function Probe({ query }: { query: string }) {
      const result = usePostSearch({ query, scope: 'all', enabled: true, sessionId: 'sid', request })
      useLayoutEffect(() => { latest.current = result })
      return null
    }
    try {
      await act(async () => root.render(<Probe query="beach" />))
      await act(async () => { await vi.advanceTimersByTimeAsync(500) })
      await act(async () => { await latest.current?.loadMore() })
      expect(latest.current?.posts.map(post => post.id)).toEqual([10, 9, 8, 7, 6, 5])
      expect(latest.current?.hasMore).toBe(false)
      await act(async () => { await latest.current?.loadMore() })
      await act(async () => root.render(<Probe query="other" />))
      await act(async () => { await vi.advanceTimersByTimeAsync(500) })
      await act(async () => root.render(<Probe query="beach" />))
      expect(latest.current?.hasMore).toBe(false)
      await act(async () => { await latest.current?.loadMore() })
      expect(requests).toEqual([['beach', null], ['beach', '6'], ['other', null]])
    } finally {
      await act(async () => root.unmount())
      actEnvironment.IS_REACT_ACT_ENVIRONMENT = previousAct
    }
  })

  it('patches only affected lists and retains an updated inactive query without requesting again', async () => {
    vi.useFakeTimers()
    const actEnvironment = globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }
    const previousAct = actEnvironment.IS_REACT_ACT_ENVIRONMENT
    actEnvironment.IS_REACT_ACT_ENVIRONMENT = true
    const host = document.createElement('div')
    const root = createRoot(host)
    const makePost = (id: number): Post => ({ id, author: 'alice', content: 'beach', likes: 0, liked: false, comments: [], createdAt: '' })
    const request = vi.fn(async (path: string) => {
      const params = new URL('https://example.test' + path).searchParams
      return Response.json([makePost(params.get('scope') === 'following' ? 100 : params.get('q') === 'beach' ? 1 : 2)])
    })
    const latest: { search?: ReturnType<typeof usePostSearch>; following?: ReturnType<typeof useFollowingPosts> } = {}
    function Probe({ query }: { query: string }) {
      const search = usePostSearch({ query, scope: 'all', enabled: true, sessionId: 'sid', request })
      const following = useFollowingPosts({ sessionId: 'sid', enabled: true, request })
      useLayoutEffect(() => { latest.search = search; latest.following = following })
      return <div>{search.posts.map(post => post.likes).join(',')}</div>
    }
    try {
      await act(async () => root.render(<Probe query="beach" />))
      await act(async () => { await vi.advanceTimersByTimeAsync(500) })
      const beach = latest.search!.posts
      const following = latest.following!.posts
      expect(beach.map(p => p.id)).toEqual([1])
      expect(following.map(p => p.id)).toEqual([100])
      const absent = vi.fn((p: Post) => p)
      await act(async () => {
        latest.search!.patchPost(999, absent)
        latest.following!.patchPost(999, absent)
      })
      expect(absent).not.toHaveBeenCalled()
      expect(latest.search!.posts).toBe(beach)
      expect(latest.following!.posts).toBe(following)
      await act(async () => root.render(<Probe query="other" />))
      await act(async () => { await vi.advanceTimersByTimeAsync(500) })
      const other = latest.search!.posts
      const calls = request.mock.calls.length
      await act(async () => {
        latest.search!.patchPost(1, p => ({ ...p, likes: 9 }))
        latest.following!.patchPost(1, p => ({ ...p, likes: 9 }))
      })
      expect(latest.search!.posts).toBe(other)
      expect(latest.following!.posts).toBe(following)
      await act(async () => root.render(<Probe query="beach" />))
      expect(latest.search!.posts[0].likes).toBe(9)
      expect(request).toHaveBeenCalledTimes(calls)
      await act(async () => latest.following!.patchPost(100, p => ({ ...p, likes: 5 })))
      expect(latest.following!.posts[0].likes).toBe(5)
      expect(latest.search!.posts[0].likes).toBe(9)
    } finally {
      await act(async () => root.unmount())
      actEnvironment.IS_REACT_ACT_ENVIRONMENT = previousAct
    }
  })

  it.each(['query', 'account'])('aborts an old page request when the %s changes', async change => {
    vi.useFakeTimers()
    const previousAct = (globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT
    ;(globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true
    const host = document.createElement('div')
    document.body.append(host)
    const root = createRoot(host)
    let resolveOldPage: ((response: Response) => void) | undefined
    let oldPageSignal: AbortSignal | undefined
    const request = (path: string, init?: RequestInit): Promise<Response> => {
      if (path.includes('&before=')) {
        oldPageSignal = init?.signal as AbortSignal
        return new Promise(resolve => { resolveOldPage = resolve })
      }
      const q = new URL('https://example.test' + path).searchParams.get('q')
      const ids = q === 'a' ? [10, 9, 8, 7, 6] : [20]
      return Promise.resolve(new Response(JSON.stringify(ids.map(id => ({ id, content: q }))), { status: 200 }))
    }
    const latest: { current: ReturnType<typeof usePostSearch> | null } = { current: null }
    const nextRequest = async () => Response.json([{ id: 20 }])
    function Probe({ query, sessionId = 'sid' }: { query: string; sessionId?: string }) {
      const result = usePostSearch({ query, scope: 'all', enabled: true, sessionId, request: sessionId === 'sid' ? request : nextRequest })
      useLayoutEffect(() => { latest.current = result })
      return <div>{result.posts.map(post => post.id).join(',')}</div>
    }

    try {
      await act(async () => root.render(<Probe query="a" />))
      await act(async () => { await vi.advanceTimersByTimeAsync(500) })
      expect(latest.current?.hasMore).toBe(true)
      await act(async () => { void latest.current?.loadMore() })
      expect(oldPageSignal?.aborted).toBe(false)
      await act(async () => root.render(<Probe query={change === 'query' ? 'b' : 'a'} sessionId={change === 'account' ? 'other-sid' : 'sid'} />))
      expect(oldPageSignal?.aborted).toBe(true)
      resolveOldPage?.(new Response(JSON.stringify([{ id: 5, content: 'a' }]), { status: 200 }))
      await act(async () => { await vi.advanceTimersByTimeAsync(500) })
      expect(latest.current?.posts.map(post => post.id)).toEqual([20])
      expect(host.textContent).toBe('20')
    } finally {
      await act(async () => root.unmount())
      host.remove()
      ;(globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = previousAct
    }
  })

  it.each([
    ['deletes the last result', false],
    ['unsaves every result and revisits the cached search', true],
  ])('keeps the page cursor when a user %s', async (_name, removeAll) => {
    vi.useFakeTimers()
    const actEnvironment = globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }
    const previousAct = actEnvironment.IS_REACT_ACT_ENVIRONMENT
    actEnvironment.IS_REACT_ACT_ENVIRONMENT = true
    const host = document.createElement('div')
    document.body.append(host)
    const root = createRoot(host)
    const makePost = (id: number) => ({ id, content: 'beach', author: 'author', saved: true }) as Post
    const requests: Array<{ query: string | null; scope: string | null; before: string | null }> = []
    let pageAttempts = 0
    const request = async (path: string) => {
      const params = new URL('https://example.test' + path).searchParams
      const before = params.get('before')
      const query = params.get('q')
      requests.push({ query, scope: params.get('scope'), before })
      if (before && ++pageAttempts === 1) return new Response(null, { status: 500 })
      return Response.json((before ? [5, 4] : query === 'beach' ? [10, 9, 8, 7, 6] : [20]).map(makePost))
    }
    const latest: { current?: ReturnType<typeof usePostSearch> } = {}
    function Probe({ query }: { query: string }) {
      const result = usePostSearch({ query, scope: 'saved', enabled: true, sessionId: 'sid', request })
      useLayoutEffect(() => { latest.current = result })
      return <div>{result.posts.map(post => post.id).join(',')}</div>
    }

    try {
      await act(async () => root.render(<Probe query="beach" />))
      await act(async () => { await vi.advanceTimersByTimeAsync(500) })
      await act(async () => {
        if (removeAll) for (const id of [10, 9, 8, 7, 6]) latest.current?.syncPost({ ...makePost(id), saved: false })
        else latest.current?.removePost(6)
      })
      if (removeAll) {
        await act(async () => root.render(<Probe query="other" />))
        await act(async () => { await vi.advanceTimersByTimeAsync(500) })
        expect(host.textContent).toBe('20')
        await act(async () => root.render(<Probe query="beach" />))
        expect(requests.filter(item => item.query === 'beach')).toHaveLength(1)
      }
      expect(host.textContent).toBe(removeAll ? '' : '10,9,8,7')
      expect(latest.current?.hasMore).toBe(true)
      await act(async () => { await latest.current?.loadMore() })
      expect(requests.at(-1)).toEqual({ query: 'beach', scope: 'saved', before: '6' })
      expect(latest.current?.error).toBeTruthy()
      await act(async () => latest.current?.retry())
      expect(requests.slice(-2)).toEqual(Array.from({ length: 2 }, () => ({ query: 'beach', scope: 'saved', before: '6' })))
      expect(host.textContent).toBe(removeAll ? '5,4' : '10,9,8,7,5,4')
      expect(latest.current?.hasMore).toBe(false)
      expect(latest.current?.error).toBe('')
    } finally {
      await act(async () => root.unmount())
      host.remove()
      actEnvironment.IS_REACT_ACT_ENVIRONMENT = previousAct
    }
  })

  it('deduplicates page results while preserving the raw cursor and page size', async () => {
    vi.useFakeTimers()
    const actEnvironment = globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }
    const previousAct = actEnvironment.IS_REACT_ACT_ENVIRONMENT
    actEnvironment.IS_REACT_ACT_ENVIRONMENT = true
    const root = createRoot(document.createElement('div'))
    const cursors: Array<string | null> = []
    const request = async (path: string) => {
      const params = new URL('https://example.test' + path).searchParams
      const before = params.get('before')
      cursors.push(before)
      const ids = before === '6' ? [6, 5, 5, 4, 5] : before === '5' ? [4, 4, 3] : [10, 9, 8, 7, 6]
      return Response.json(ids.map((id, position) => ({ id, content: String(position) })))
    }
    const latest: { current?: ReturnType<typeof usePostSearch> } = {}
    function Probe({ query }: { query: string }) {
      const result = usePostSearch({ query, scope: 'all', enabled: true, sessionId: 'sid', request })
      useLayoutEffect(() => { latest.current = result })
      return null
    }
    try {
      await act(async () => root.render(<Probe query="beach" />))
      await act(async () => { await vi.advanceTimersByTimeAsync(500) })
      await act(async () => { await latest.current?.loadMore() })
      expect(latest.current?.posts.map(post => post.id)).toEqual([10, 9, 8, 7, 6, 5, 4])
      expect(latest.current?.posts.find(post => post.id === 5)?.content).toBe('1')
      expect(latest.current?.hasMore).toBe(true)
      await act(async () => root.render(<Probe query="other" />))
      await act(async () => { await vi.advanceTimersByTimeAsync(500) })
      await act(async () => root.render(<Probe query="beach" />))
      expect(latest.current?.posts.map(post => post.id)).toEqual([10, 9, 8, 7, 6, 5, 4])
      await act(async () => { await latest.current?.loadMore() })
      expect(cursors).toEqual([null, '6', null, '5'])
      expect(latest.current?.posts.map(post => post.id)).toEqual([10, 9, 8, 7, 6, 5, 4, 3])
      expect(latest.current?.hasMore).toBe(false)
    } finally {
      await act(async () => root.unmount())
      actEnvironment.IS_REACT_ACT_ENVIRONMENT = previousAct
    }
  })
})
