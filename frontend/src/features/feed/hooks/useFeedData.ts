import { useEffect, useRef, useState, type Dispatch, type RefObject, type SetStateAction } from 'react'
import type { AppDataContext } from '../../../shared/types/api'
import { FEED_PAGE_SIZE, type Post } from '../types'
import { useFeedStories } from './useFeedStories'
import { appendUniquePosts, isCurrentFeedRefresh, mergeRefreshedPosts, nextLegacyPostBefore, parseRankedFeedPage } from '../utils/feedRequestState'
import { useLatest } from '../../../shared/hooks/useLatest'
import { useScopedState } from '../../../shared/hooks/useScopedState'
type Options = AppDataContext & {
  actionLocks: RefObject<Set<string>>
  setActivePostId: Dispatch<SetStateAction<number | null>>
}
export function useFeedData({
  session,
  sessionRef,
  apiFetch,
  setStatus,
  setNotice,
  actionLocks,
  setActivePostId,
}: Options) {
  const feedRevision = useRef(0)
  const feedLoads = useRef(0)
  const [posts, setPosts] = useState<Post[]>([])
  const postsLengthRef = useLatest(posts.length)
  const rankedPaging = useRef<{ sessionId: string | undefined; headIds: number[]; nextCursor?: string } | null>(null)
  const savedScope = session?.sessionId ?? null
  const [savedPosts, setSavedPosts] = useScopedState<Post[]>(savedScope, [])
  const [hasMoreSavedPosts, setHasMoreSavedPosts] = useScopedState(savedScope, false)
  const [savedPostsBusy, setSavedPostsBusy] = useScopedState(savedScope, false)
  const [savedLoadedSession, setSavedLoadedSession] = useScopedState<string | null>(savedScope, null)
  const savedQuery = useRef<{ sessionId: string; pending: boolean; loadedAt: number; before: number | null; paged: boolean } | null>(null)
  const [hasMorePosts, setHasMorePosts] = useState(false)
  const [postsLoadingMore, setPostsLoadingMore] = useState(false)
  const [postsPagingError, setPostsPagingError] = useState(false)
  const [savedPagingError, setSavedPagingError] = useScopedState(savedScope, false)
  const postsPagingBusy = useRef(false)
  const { stories, setStories, refreshStories, storyLoadState } = useFeedStories({ session, sessionRef, apiFetch, setStatus, setNotice })

  async function refreshPosts(options?: { preserveOrder?: boolean; replace?: boolean }) {
    if (options?.replace) {
      rankedPaging.current = null
      ++feedRevision.current
      setPosts([])
      setHasMorePosts(false)
      setPostsPagingError(false)
    }
    const revision = feedRevision.current
    const request = ++feedLoads.current
    const sessionId = session?.sessionId
    const isCurrentRefresh = () => isCurrentFeedRefresh(
      { sessionId, revision, sequence: request },
      { sessionId: sessionRef.current?.sessionId, revision: feedRevision.current, sequence: feedLoads.current },
    )
    try {
      const response = await apiFetch(`/api/posts?ranked=1&limit=${FEED_PAGE_SIZE}&comments=preview`, { cache: 'no-store' })
      if (!response.ok) {
        if (isCurrentRefresh() && (options?.replace || postsLengthRef.current === 0)) setPostsPagingError(true)
        return
      }
      const page = parseRankedFeedPage(await response.json())
      const data = page.posts
      if (!isCurrentRefresh() ||
        (!options?.replace && [...actionLocks.current].some((key) => key.startsWith('feed:')))) return
      const previous = rankedPaging.current
      const sameSession = previous?.sessionId === sessionId && previous !== null
      const headIds = data.map(post => post.id)
      const preserve = !options?.replace && sameSession && postsLengthRef.current > 0 && options?.preserveOrder === true
      const sameHead = !options?.replace && sameSession && postsLengthRef.current > 0 &&
        previous.headIds.length === headIds.length && headIds.every((id, i) => id === previous.headIds[i])
      if (preserve) {
        // Keep the current cursor and order while the reader is away from the top.
        setPosts(current => mergeRefreshedPosts(current, data, true))
      } else if (sameHead) {
        // Refresh the backend-ranked head, retaining any already loaded tail.
        setPosts(current => mergeRefreshedPosts(current, data, false))
      } else {
        // A new ranked head invalidates the old pagination boundary.
        ++feedRevision.current
        rankedPaging.current = { sessionId, headIds, nextCursor: page.nextCursor }
        setPosts(data)
        setHasMorePosts(Boolean(page.nextCursor))
        setPostsPagingError(false)
      }
    } catch {
      if (!isCurrentRefresh()) return
      if (options?.replace || postsLengthRef.current === 0) setPostsPagingError(true)
      setStatus('Đang kết nối lại...')
    }
  }

  async function loadMorePosts() {
    const pageState = rankedPaging.current
    if (!session || postsPagingBusy.current || !hasMorePosts || !pageState?.nextCursor || pageState.sessionId !== session.sessionId) return
    const sessionId = session.sessionId
    const revision = feedRevision.current
    const cursor = pageState.nextCursor
    postsPagingBusy.current = true
    setPostsLoadingMore(true)
    setPostsPagingError(false)
    try {
      const response = await apiFetch(`/api/posts?ranked=1&limit=${FEED_PAGE_SIZE}&cursor=${encodeURIComponent(cursor)}&comments=preview`, { cache: 'no-store' })
      if (!response.ok) throw new Error('Không tải thêm được bài viết')
      const page = parseRankedFeedPage(await response.json())
      if (sessionRef.current?.sessionId !== sessionId || revision !== feedRevision.current || rankedPaging.current !== pageState) return
      rankedPaging.current = { ...pageState, nextCursor: page.nextCursor }
      setHasMorePosts(Boolean(page.nextCursor))
      setPosts(current => appendUniquePosts(current, page.posts))
    } catch {
      if (sessionRef.current?.sessionId === sessionId && revision === feedRevision.current) {
        setPostsPagingError(true)
        setNotice('Không tải thêm được bài viết. Hãy thử lại.', 'error')
      }
    } finally {
      postsPagingBusy.current = false
      if (sessionRef.current?.sessionId === sessionId) setPostsLoadingMore(false)
    }
  }

  async function loadSavedPosts(more = false, mode: 'open' | 'refresh' = 'open') {
    if (!session) return
    const sessionId = session.sessionId
    const query = savedQuery.current?.sessionId === sessionId
      ? savedQuery.current
      : { sessionId, pending: false, loadedAt: 0, before: null, paged: false }
    const previousBefore = more ? query.before : null
    if (query.pending || (more && previousBefore === null)) return
    // Match the session response cache's feed freshness window.
    if (!more && mode !== 'refresh' && Date.now() - query.loadedAt < 15_000) return
    savedQuery.current = query
    const current = () => savedQuery.current === query && sessionRef.current?.sessionId === sessionId
    query.pending = true
    setSavedPostsBusy(true)
    setSavedPagingError(false)
    try {
      const before = previousBefore === null ? '' : '&before=' + previousBefore
      const response = await apiFetch('/api/posts?scope=saved&limit=' + FEED_PAGE_SIZE + before + '&comments=preview',
        mode === 'refresh' ? { cache: 'reload' } : {})
      if (!response.ok) throw new Error('Không tải được các bài đã lưu.')
      const data = await response.json() as Post[]
      if (!current()) return
      const head = more ? data : appendUniquePosts([], data)
      setSavedPosts(existing => more ? appendUniquePosts(existing, data) : mode === 'refresh' ? head : appendUniquePosts(head, existing))
      // Reopening merges a fresh head into the accepted tail. Local edits or
      // deduplication never change that tail's transport cursor.
      if (more || mode === 'refresh' || !query.paged) {
        query.before = data.length === FEED_PAGE_SIZE ? nextLegacyPostBefore(data, previousBefore) : null
        query.paged = more
        setHasMoreSavedPosts(query.before !== null)
      }
      if (!more) {
        setSavedLoadedSession(sessionId)
        query.loadedAt = Date.now()
      }
    } catch {
      if (current()) setSavedPagingError(true)
    } finally {
      query.pending = false
      if (current()) setSavedPostsBusy(false)
    }
  }

  function resetSavedPosts() {
    savedQuery.current = null
    setSavedPosts([])
    setHasMoreSavedPosts(false)
    setSavedPostsBusy(false)
    setSavedLoadedSession(null)
    setSavedPagingError(false)
  }

  function syncFeedPost(updated: Post) {
    setPosts(current => current.map(p => p.id === updated.id ? updated : p))
    setSavedPosts(current => {
      if (!updated.saved) return current.filter(p => p.id !== updated.id)
      const exists = current.some(p => p.id === updated.id)
      return exists ? current.map(p => p.id === updated.id ? updated : p) : [updated, ...current]
    })
  }

  function removeFeedPost(id: number) {
    setPosts(current => current.filter(p => p.id !== id))
    setSavedPosts(current => current.filter(p => p.id !== id))
    setActivePostId(current => current === id ? null : current)
  }

  useEffect(() => () => {
    if (savedQuery.current?.sessionId === savedScope) savedQuery.current = null
  }, [savedScope])

  return {
    feedRevision,
    feedLoads,
    posts,
    setPosts,
    savedPosts,
    setSavedPosts,
    hasMoreSavedPosts,
    savedPostsBusy,
    savedPostsLoaded: savedLoadedSession === session?.sessionId,
    resetSavedPosts,
    hasMorePosts,
    setHasMorePosts,
    postsLoadingMore,
    setPostsLoadingMore,
    postsPagingError,
    savedPagingError,
    postsPagingBusy,
    stories,
    setStories,
    refreshPosts,
    loadMorePosts,
    loadSavedPosts,
    syncFeedPost,
    removeFeedPost,
    refreshStories,
    storyLoadState,
  }
}
