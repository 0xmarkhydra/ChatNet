import { useEffect, useRef, useState } from 'react'
import { useScopedState } from '../../../shared/hooks/useScopedState'
import type { ApiRequest } from '../../../shared/types/api'
import { FEED_PAGE_SIZE, type Post } from '../types'
import { useLatest } from '../../../shared/hooks/useLatest'
import { appendUniquePosts, nextLegacyPostBefore } from '../utils/feedRequestState'
import { patchPostList } from '../utils/postCacheMutation'

type State = {
  sessionId: string
  posts: Post[]
  loading: boolean
  loadingMore: boolean
  before: number | null
  error: string
  loaded: boolean
}
const empty = (sessionId = ''): State => ({
  sessionId, posts: [], loading: false, loadingMore: false, before: null, error: '', loaded: false,
})

export function useFollowingPosts({
  sessionId, enabled, request,
}: {
  sessionId?: string
  enabled: boolean
  request: ApiRequest
}) {
  const [refreshVersion, setRefreshVersion] = useState(0)
  // Every session and refresh belongs to a distinct visit. Late results from
  // a previous visit cannot overwrite current state, including A → B → A.
  const [state, setState] = useScopedState<State>(
    JSON.stringify([sessionId || '']),
    empty(),
  )
  const loadedScope = useRef<{ sessionId: string; version: number } | null>(null)
  const revision = useRef(0)
  const busy = useRef(false)
  const pagingAbort = useRef<AbortController | null>(null)
  const requestRef = useLatest(request)
  const current = (state.sessionId === sessionId || !state.sessionId)
    ? { ...state, sessionId: sessionId || '', loading: state.loading || (enabled && !state.loaded && !state.error) }
    : { ...empty(sessionId || ''), loading: enabled }

  useEffect(() => () => { loadedScope.current = null }, [sessionId])

  useEffect(() => {
    if (!enabled || !sessionId) return
    let cancelled = false
    const generation = revision
    const id = ++generation.current
    busy.current = false
    pagingAbort.current?.abort()
    pagingAbort.current = null
    const abort = new AbortController()
    if (!(loadedScope.current?.sessionId === sessionId && loadedScope.current.version === refreshVersion)) void (async () => {
      try {
        const response = await requestRef.current('/api/posts?scope=following&limit=' + FEED_PAGE_SIZE + '&comments=preview', {
          signal: abort.signal, cache: 'no-store',
        })
        if (!response.ok) throw new Error('Không tải được bài viết từ bạn bè.')
        const posts = await response.json() as Post[]
        if (cancelled || id !== revision.current) return
        if (!Array.isArray(posts) || posts.some(post => !Number.isSafeInteger(post?.id) || post.id <= 0)) throw new Error('Danh sách bài viết không hợp lệ.')
        loadedScope.current = { sessionId, version: refreshVersion }
        setState({ sessionId, posts: appendUniquePosts([], posts), loading: false, loadingMore: false,
          before: posts.length === FEED_PAGE_SIZE ? nextLegacyPostBefore(posts) : null,
          error: '', loaded: true })
      } catch {
        if (!cancelled && id === revision.current) {
          setState(previous => (!previous.sessionId || previous.sessionId === sessionId)
            ? { ...previous, sessionId, loading: false, error: 'Không tải được bài viết từ bạn bè.', loaded: true }
            : previous)
        }
      }
    })()
    return () => {
      cancelled = true
      abort.abort()
      pagingAbort.current?.abort()
      pagingAbort.current = null
      ++generation.current
      busy.current = false
      setState(previous => previous.loadingMore ? { ...previous, loadingMore: false } : previous)
    }
  }, [enabled, sessionId, refreshVersion, requestRef, setState])

  async function loadMore() {
    // Page from the last accepted server response, not the mutable visible list.
    const before = current.before
    if (!enabled || !sessionId || current.loading || current.loadingMore || before === null || busy.current) return
    busy.current = true
    const id = revision.current
    const abort = new AbortController()
    pagingAbort.current = abort
    setState(previous => ({ ...previous, loadingMore: true, error: '' }))
    try {
      const response = await requestRef.current('/api/posts?scope=following&limit=' + FEED_PAGE_SIZE + '&before=' + before + '&comments=preview', { cache: 'no-store', signal: abort.signal })
      if (!response.ok) throw new Error('Không thể tải thêm bài viết.')
      const posts = await response.json() as Post[]
      if (abort.signal.aborted || id !== revision.current) return
      if (!Array.isArray(posts) || posts.some(post => !Number.isSafeInteger(post?.id) || post.id <= 0)) throw new Error('Danh sách bài viết không hợp lệ.')
      setState(previous => {
        if (previous.sessionId !== sessionId) return previous
        return {
          ...previous, posts: appendUniquePosts(previous.posts, posts),
          loadingMore: false,
          before: posts.length === FEED_PAGE_SIZE ? nextLegacyPostBefore(posts, before) : null,
          error: '',
        }
      })
    } catch {
      if (!abort.signal.aborted && id === revision.current) setState(previous =>
        previous.sessionId === sessionId
          ? { ...previous, loadingMore: false, error: 'Không tải thêm được bài viết từ bạn bè.' }
          : previous)
    } finally {
      if (pagingAbort.current === abort) {
        pagingAbort.current = null
        busy.current = false
      }
    }
  }

  function syncPost(post: Post) {
    setState(previous => previous.sessionId === sessionId
      ? { ...previous, posts: previous.posts.map(item => item.id === post.id ? post : item) }
      : previous)
  }
  function patchPost(id: number, update: (post: Post) => Post) {
    setState(previous => {
      if (previous.sessionId !== sessionId) return previous
      const posts = patchPostList(previous.posts, id, update)
      return posts === previous.posts ? previous : { ...previous, posts }
    })
  }
  function removePost(id: number) {
    setState(previous => previous.sessionId === sessionId
      ? { ...previous, posts: previous.posts.filter(post => post.id !== id) }
      : previous)
  }

  return {
    refresh: (clear = false) => {
      // A preference change can revoke eligibility, including while this tab is hidden.
      ++revision.current
      pagingAbort.current?.abort()
      loadedScope.current = null
      setState(previous => clear ? empty(sessionId) : {
        ...previous, loading: true, loadingMore: false, error: '',
      })
      setRefreshVersion(value => value + 1)
    },
    syncPost,
    patchPost,
    removePost,
    posts: current.posts,
    loading: current.loading,
    loadingMore: current.loadingMore,
    hasMore: current.before !== null,
    error: current.error,
    loadMore,
  }
}
