import { useEffect, useState } from 'react'
import type { Dispatch, RefObject, SetStateAction } from 'react'
import { useLatest } from '../../../shared/hooks/useLatest'
import type { ApiRequest } from '../../../shared/types/api'
import type { Session } from '../../../shared/types/session'
import type { Tab } from '../../../shared/types/navigation'
import type { Post } from '../types'
import { requestPostDetail } from '../api/posts'

type Options = {
  sessionId: string | null
  sessionToken: string | null
  sessionRef: RefObject<Session | null>
  tab: Tab
  routeSearch: string
  routePostId: number | null
  detailCommentId?: number | null
  request: ApiRequest
  setTab: (tab: Tab) => void
  setPosts: Dispatch<SetStateAction<Post[]>>
  setActivePostId?: Dispatch<SetStateAction<number | null>>
  onError: (message: string) => void
  patchRef?: RefObject<((id: number, update: (post: Post) => Post) => void) | null>
}

/** Load a shared post URL without leaking late responses into another login visit. */
export function usePostRouteLoad({
  sessionId, sessionToken, sessionRef, tab, routeSearch, routePostId, detailCommentId, request,
  setTab, setPosts, setActivePostId, onError, patchRef,
}: Options) {
  const callbacks = useLatest({ request, setTab, setPosts, setActivePostId, onError })
  // A deep-linked post may be absent from the current Feed page; keep it outside
  // the ordered Feed collection so opening comments never changes the timeline.
  const includeComments = detailCommentId != null
  const [loaded, setLoaded] = useState<{ sessionId: string; post: Post; includeComments: boolean } | null>(null)

  useEffect(() => {
    if (!sessionToken || !sessionId || sessionRef.current?.sessionId !== sessionId) return
    const params = new URLSearchParams(routeSearch)
    if (tab !== 'feed' && params.get('tab') !== 'feed') return
    if (tab !== 'feed') callbacks.current.setTab('feed')
    const id = routePostId ?? Number(params.get('post'))
    if (!Number.isSafeInteger(id) || id <= 0) return

    let cancelled = false
    const isCurrent = () => !cancelled && sessionRef.current?.sessionId === sessionId

    void requestPostDetail(callbacks.current.request, id, includeComments)
      .then(async (response) => {
        if (!response.ok)
          throw new Error(response.status === 404
            ? 'Bài viết không tồn tại hoặc bạn không có quyền xem.'
            : 'Không thể mở bài viết.')
        return response.json() as Promise<Post>
      })
      .then((post) => {
        if (!isCurrent()) return
        // Refresh an existing Feed card in place; never prepend a viewed post.
        callbacks.current.setPosts(current => current.map(item =>
          item.id === post.id ? { ...post, comments: item.comments } : item,
        ))
        setLoaded({ sessionId, post, includeComments })
        callbacks.current.setActivePostId?.(post.id)
      })
      .catch((error) => {
        if (isCurrent())
          callbacks.current.onError(error instanceof Error ? error.message : 'Không thể mở bài viết.')
      })
    return () => { cancelled = true }
  }, [sessionId, sessionToken, sessionRef, tab, routeSearch, routePostId, includeComments, callbacks])

  useEffect(() => {
    if (!patchRef) return
    patchRef.current = (id, update) => setLoaded(current => current?.sessionId === sessionId && current.post.id === id ? { ...current, post: update(current.post) } : current)
    return () => { patchRef.current = null }
  }, [patchRef, sessionId])

  const currentId = routePostId ?? Number(new URLSearchParams(routeSearch).get('post'))
  return loaded?.sessionId === sessionId && loaded.post.id === currentId && (!includeComments || loaded.includeComments) ? loaded.post : null
}