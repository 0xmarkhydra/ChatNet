import { useCallback, useEffect, useMemo, useRef } from 'react'
import { getCommentPage } from '../api/comments'
import type { CommentSortOrder, FeedComment } from '../types'
import type { ApiRequest } from '../../../shared/types/api'
import { useScopedState } from '../../../shared/hooks/useScopedState'
import { useLatest } from '../../../shared/hooks/useLatest'

const PAGE_SIZE = 10
const CACHE_TTL = 120_000
type Page = { ids: number[]; cursor?: string; hasMore: boolean; status: 'idle' | 'loading' | 'ready' | 'error' }
type Cache = {
  entities: Record<number, FeedComment>
  roots: Partial<Record<CommentSortOrder, Page>>
  replies: Record<number, Page>
  completeRoots?: number[]
  loadedAt: number
}
const emptyPage: Page = { ids: [], hasMore: true, status: 'idle' }
const emptyCache: Cache = { entities: {}, roots: {}, replies: {}, loadedAt: 0 }

function unique(ids: number[]) { return [...new Set(ids)] }
function rank(ids: number[], entities: Cache['entities'], sort: CommentSortOrder) {
  return [...ids].sort((a, b) => {
    const first = entities[a], second = entities[b]
    if (sort === 'engagement') {
      const score = (comment: FeedComment) => (comment.likes ?? 0) + (comment.threadReplyCount ?? 0)
      const diff = score(second) - score(first)
      if (diff) return diff
    }
    const diff = Date.parse(first.createdAt) - Date.parse(second.createdAt) || a - b
    return sort === 'oldest' ? diff : -diff
  })
}
function materialize(page: Page, entities: Cache['entities']) {
  return { ...page, items: page.ids.flatMap(id => entities[id] ? [entities[id]] : []) }
}
function getPage(cache: Cache, sort: CommentSortOrder, root: number) {
  return (root ? cache.replies[root] : cache.roots[sort]) ?? emptyPage
}
function putPage(cache: Cache, sort: CommentSortOrder, root: number, page: Page): Cache {
  return root ? { ...cache, replies: { ...cache.replies, [root]: page } } : { ...cache, roots: { ...cache.roots, [sort]: page } }
}
function localRootPage(cache: Cache, sort: CommentSortOrder, size: number, focus?: number): Page {
  const ordered = rank(cache.completeRoots ?? [], cache.entities, sort)
  const ids = ordered.slice(0, size)
  if (focus && ordered.includes(focus) && !ids.includes(focus)) ids.push(focus)
  return { ids, hasMore: ordered.length > size, status: 'ready' }
}

export function useCommentPages(request: ApiRequest | undefined, postId: number | undefined, sessionId: string | undefined, sort: CommentSortOrder, focus?: number) {
  const enabled = Boolean(request && postId)
  // All three sorts share one normalized cache for the current post/session visit.
  const scope = enabled ? JSON.stringify([sessionId, postId, focus]) : null
  const [cache, setCache] = useScopedState(scope, emptyCache)
  const cacheRef = useLatest(cache)
  const requestRef = useLatest(request)
  const lifetime = useRef<{ scope: string | null; controller: AbortController; pending: Set<string>; revision: number } | null>(null)

  const load = useCallback(async (order: CommentSortOrder, root: number, cursor?: string) => {
    const visit = lifetime.current
    const fetchPage = requestRef.current
    const key = root ? 'reply:' + root : order
    if (!scope || !postId || !fetchPage || !visit || visit.scope !== scope || visit.controller.signal.aborted || visit.pending.has(key)) return
    const revision = visit.revision
    const current = () => lifetime.current === visit && !visit.controller.signal.aborted && visit.revision === revision
    visit.pending.add(key)
    setCache(previous => putPage(previous, order, root, { ...getPage(previous, order, root), status: 'loading' }))
    try {
      const page = await getCommentPage(fetchPage, postId, { sort: root ? 'oldest' : order, cursor, root: root || undefined, focus: root === 0 && !cursor ? focus : undefined, signal: AbortSignal.any([visit.controller.signal, AbortSignal.timeout(30_000)]) })
      if (!current()) return
      setCache(previous => {
        const entities = { ...previous.entities }
        const incoming = page.focused ? [...page.items, page.focused] : page.items
        for (const item of incoming) entities[item.id] = item
        const ids = unique([...getPage(previous, order, root).ids, ...incoming.map(item => item.id)])
        const result = putPage({ ...previous, entities, loadedAt: root ? previous.loadedAt : previous.loadedAt || Date.now() }, order, root, {
          ids, cursor: page.nextCursor, hasMore: page.hasMore, status: 'ready',
        })
        if (!root) {
          const knownRoots = unique(Object.values(result.roots).flatMap(value => value?.ids ?? []))
          // A complete union from different sort orders is also reusable. A live
          // engagement cursor alone can miss rows if scores move between requests.
          if (page.rootCount !== undefined ? knownRoots.length === page.rootCount : !page.hasMore && order !== 'engagement') {
            result.completeRoots = page.rootCount === undefined ? ids : knownRoots
          } else if (result.completeRoots && page.rootCount !== undefined && result.completeRoots.length !== page.rootCount) {
            result.completeRoots = undefined
          }
        }
        return result
      })
    } catch {
      if (current()) setCache(previous => putPage(previous, order, root, { ...getPage(previous, order, root), status: 'error' }))
    } finally {
      if (current()) visit.pending.delete(key)
    }
  }, [scope, postId, focus, requestRef, setCache])

  useEffect(() => {
    const visit = { scope, controller: new AbortController(), pending: new Set<string>(), revision: 0 }
    lifetime.current = visit
    return () => {
      visit.controller.abort()
      if (lifetime.current === visit) lifetime.current = null
    }
  }, [scope])

  useEffect(() => {
    if (!scope) return
    const visit = lifetime.current
    const snapshot = cacheRef.current
    if (snapshot.loadedAt && Date.now() - snapshot.loadedAt >= CACHE_TTL) {
      if (visit) { visit.revision++; visit.pending.clear() }
      setCache(emptyCache)
      void load(sort, 0)
      return
    }
    if (snapshot.roots[sort]) return
    if (snapshot.completeRoots) {
      setCache(previous => putPage(previous, sort, 0, localRootPage(previous, sort, PAGE_SIZE, focus)))
    } else void load(sort, 0)
  }, [scope, sort, focus, cacheRef, load, setCache])

  const loadMore = useCallback((root = 0) => {
    const snapshot = cacheRef.current
    const page = getPage(snapshot, sort, root)
    if (page.status === 'loading' || !page.hasMore) return
    if (!root && snapshot.completeRoots) {
      setCache(previous => putPage(previous, sort, 0, localRootPage(previous, sort, page.ids.length + PAGE_SIZE, focus)))
    } else void load(sort, root, page.cursor)
  }, [sort, focus, cacheRef, setCache, load])

  // The legacy write response contains all authorized comments. Reuse the root
  // dataset to re-rank every cached sort, but keep replies lazy and page sizes bounded.
  function reconcile(all: FeedComment[] | void, added?: { author: string; content: string; parentId?: number; root?: number }) {
    if (!enabled || !all) return
    const visit = lifetime.current
    if (!visit || visit.scope !== scope || visit.controller.signal.aborted) return
    visit.revision++; visit.pending.clear()
    const byId = new Map(all.map(comment => [comment.id, comment]))
    const rootById = new Map<number, number>()
    const counts = new Map<number, number>()
    const direct = new Map<number, number>()
    for (const comment of [...all].sort((a, b) => a.id - b.id)) {
      const root = (comment.parentId && rootById.get(comment.parentId)) || comment.id
      rootById.set(comment.id, root)
      if (root !== comment.id) counts.set(root, (counts.get(root) ?? 0) + 1)
      if (comment.parentId) direct.set(comment.parentId, (direct.get(comment.parentId) ?? 0) + 1)
    }
    const decorate = (comment: FeedComment) => ({ ...comment, replyCount: direct.get(comment.id) ?? 0, threadReplyCount: counts.get(comment.id) ?? 0 })
    const addedComment = added && [...all].reverse().find(comment => comment.author === added.author && comment.content === added.content && (comment.parentId ?? null) === (added.parentId ?? null))
    setCache(previous => {
      const completeRoots = all.filter(item => rootById.get(item.id) === item.id).map(item => item.id)
      const entities: Cache['entities'] = {}
      const keep = (id: number) => { const item = byId.get(id); if (item) entities[id] = decorate(item) }
      completeRoots.forEach(keep)
      const replies: Cache['replies'] = {}
      for (const [key, page] of Object.entries(previous.replies)) {
        const root = Number(key)
        if (!byId.has(root)) continue
        const ids = page.ids.filter(id => byId.has(id))
        ids.forEach(keep)
        replies[root] = { ...page, ids, status: page.status === 'loading' ? 'idle' : page.status, hasMore: ids.length < (counts.get(root) ?? 0) }
      }
      if (addedComment && added?.root) {
        keep(addedComment.id)
        const page = replies[added.root] ?? emptyPage
        const ids = unique([...page.ids, addedComment.id])
        replies[added.root] = { ...page, ids, hasMore: ids.length < (counts.get(added.root) ?? 0) }
      }
      const next: Cache = { entities, completeRoots, roots: {}, replies, loadedAt: Date.now() }
      for (const order of ['newest', 'oldest', 'engagement'] as const) {
        const page = previous.roots[order]
        if (page || order === sort) next.roots[order] = localRootPage(next, order, Math.max(PAGE_SIZE, page?.ids.length ?? 0), focus)
      }
      // Preserve visibility of a newly submitted root even in Oldest mode.
      if (addedComment && !added?.root) {
        const page = next.roots[sort]!
        page.ids = unique([...page.ids, addedComment.id])
        page.hasMore = page.ids.length < completeRoots.length
      }
      return next
    })
  }

  // The normalized snapshot changes only on page or entity updates, not draft renders.
  const { roots, replies, comments } = useMemo(() => {
    const active = getPage(cache, sort, 0)
    const roots = materialize(active, cache.entities)
    const replies = Object.fromEntries(Object.entries(cache.replies).map(([id, page]) => [id, materialize(page, cache.entities)]))
    const comments = [...roots.items, ...active.ids.flatMap(id => replies[id]?.items ?? [])]
    return { roots, replies, comments }
  }, [cache, sort])
  return { enabled, roots, replies, loadMore, reconcile, comments }
}
