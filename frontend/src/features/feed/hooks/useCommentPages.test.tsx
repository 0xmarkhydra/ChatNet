// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import { useCommentPages } from './useCommentPages'
import type { CommentSortOrder, FeedComment } from '../types'

it('fetches only requested pages and isolates stale requests when sorting changes', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const host = document.createElement('div')
  const root = createRoot(host)
  const pending: Array<{ path: string; resolve: (response: Response) => void }> = []
  const request = vi.fn((path: string) => new Promise<Response>(resolve => pending.push({ path, resolve })))
  let view!: ReturnType<typeof useCommentPages>
  function Probe({ sort }: { sort: CommentSortOrder }) {
    view = useCommentPages(request, 15, 'session', sort)
    return <div>{view.comments.map(c => c.id).join(',')}</div>
  }
  const page = (ids: number[], cursor?: string) => Response.json({
    items: ids.map(id => ({ id, author: 'user', content: 'comment', createdAt: '2026-01-01T00:00:00Z' })),
    totalCount: 100, rootCount: 100, hasMore: Boolean(cursor), nextCursor: cursor,
  })
  try {
    await act(async () => root.render(<Probe sort="newest" />))
    expect(pending[0].path).toBe('/api/posts/15/comments?limit=10&sort=newest')
    await act(async () => pending[0].resolve(page([100,99,98,97,96,95,94,93,92,91], '91')))
    expect(view.comments).toHaveLength(10)
    await act(async () => { view.loadMore(); view.loadMore() })
    expect(pending).toHaveLength(2)
    expect(pending[1].path).toContain('cursor=91')
    await act(async () => pending[1].resolve(page([90,89,88,87,86,85,84,83,82,81], '81')))
    expect(view.comments).toHaveLength(20)
    await act(async () => view.loadMore(100))
    expect(pending[2].path).toContain('root=100')
    await act(async () => root.render(<Probe sort="oldest" />))
    expect(view.comments).toHaveLength(0)
    expect(pending[3].path).toContain('sort=oldest')
    await act(async () => pending[2].resolve(Response.json({ items: [101,102].map(id => ({ id, parentId: 100, author: 'user', content: 'reply', createdAt: '2026-01-01T00:00:00Z' })), totalCount: 102, hasMore: false })))
    expect(view.comments).toHaveLength(0)
    await act(async () => pending[3].resolve(page([1,2,3,4,5,6,7,8,9,10], '10')))
    expect(view.comments.map(c => c.id)).toEqual([1,2,3,4,5,6,7,8,9,10])
    await act(async () => view.loadMore())
    await act(async () => pending[4].resolve(new Response(null, { status: 500 })))
    expect(view.roots.status).toBe('error')
    expect(view.comments).toHaveLength(10)
    await act(async () => view.loadMore())
    expect(pending[5].path).toContain('cursor=10')
    await act(async () => pending[5].resolve(page([11,12])))
    expect(view.comments).toHaveLength(12)
    expect(view.roots.hasMore).toBe(false)
    await act(async () => root.render(<Probe sort="newest" />))
    expect(view.roots.items).toHaveLength(20)
    expect(view.roots.cursor).toBe('81')
    expect(view.replies[100].items).toHaveLength(2)
    expect(pending).toHaveLength(6)
  } finally {
    await act(async () => root.unmount())
    vi.unstubAllGlobals()
  }
})

it('reuses a complete union for all sorts and synchronizes engagement after mutations', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const root = createRoot(document.createElement('div'))
  const all: FeedComment[] = Array.from({ length: 20 }, (_, i) => ({
    id: i + 1, author: 'user', content: 'comment', createdAt: '2026-01-01T00:00:00Z',
    likes: i === 4 ? 8 : 0, threadReplyCount: 0,
  }))
  const request = vi.fn(async (path: string) => Response.json({
    items: path.includes('sort=oldest') ? all.slice(0, 10) : all.slice(10).reverse(),
    totalCount: 20, rootCount: 20, hasMore: true, nextCursor: 'cursor',
  }))
  let view!: ReturnType<typeof useCommentPages>
  function Probe({ sort, session = 'A' }: { sort: CommentSortOrder; session?: string }) {
    view = useCommentPages(request, 15, session, sort)
    return null
  }
  try {
    await act(async () => root.render(<Probe sort="newest" />))
    expect(view.roots.items.map(c => c.id)).toEqual([20,19,18,17,16,15,14,13,12,11])
    await act(async () => root.render(<Probe sort="oldest" />))
    expect(view.roots.items.map(c => c.id)).toEqual([1,2,3,4,5,6,7,8,9,10])
    expect(request).toHaveBeenCalledTimes(2)
    await act(async () => root.render(<Probe sort="engagement" />))
    expect(view.roots.items[0].id).toBe(5)
    expect(view.roots.items).toHaveLength(10)
    expect(request).toHaveBeenCalledTimes(2)
    await act(async () => view.loadMore())
    expect(view.roots.items).toHaveLength(20)
    expect(view.roots.hasMore).toBe(false)
    expect(request).toHaveBeenCalledTimes(2)
    await act(async () => view.reconcile(all.map(c => c.id === 1 ? { ...c, likes: 9 } : c)))
    expect(view.roots.items[0].id).toBe(1)
    await act(async () => root.render(<Probe sort="oldest" />))
    expect(view.roots.items[0].likes).toBe(9)
    expect(request).toHaveBeenCalledTimes(2)
    await act(async () => root.render(<Probe sort="newest" session="B" />))
    expect(request).toHaveBeenCalledTimes(3)
  } finally {
    await act(async () => root.unmount())
    vi.unstubAllGlobals()
  }
})

it('keeps normalized projections stable on unrelated renders and refreshes them on data changes', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const root = createRoot(document.createElement('div'))
  const first: FeedComment = { id: 1, author: 'user', content: 'initial', createdAt: '2026-01-01T00:00:00Z' }
  const request = vi.fn(async () => Response.json({ items: [first], totalCount: 1, rootCount: 1, hasMore: false }))
  let view!: ReturnType<typeof useCommentPages>
  function Probe({ draft, session = 'A' }: { draft: string; session?: string }) {
    view = useCommentPages(request, 15, session, 'oldest')
    return <div>{draft}</div>
  }
  try {
    await act(async () => root.render(<Probe draft="" />))
    expect(view.comments).toEqual([first])
    const snapshot = view
    for (let i = 0; i < 20; i++) {
      await act(async () => root.render(<Probe draft={String(i)} />))
      expect(view.roots).toBe(snapshot.roots)
      expect(view.replies).toBe(snapshot.replies)
      expect(view.comments).toBe(snapshot.comments)
    }
    expect(request).toHaveBeenCalledTimes(1)
    await act(async () => view.reconcile([{ ...first, content: 'updated' }]))
    expect(view.comments).not.toBe(snapshot.comments)
    expect(view.comments[0].content).toBe('updated')
    expect(snapshot.comments[0].content).toBe('initial')
    await act(async () => root.render(<Probe draft="" session="B" />))
    expect(request).toHaveBeenCalledTimes(2)
    expect(view.comments[0].content).toBe('initial')
  } finally {
    await act(async () => root.unmount())
    vi.unstubAllGlobals()
  }
})
