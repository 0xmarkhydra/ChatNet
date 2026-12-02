import { useCallback, useEffect, useLayoutEffect, useRef, type Dispatch, type RefObject, type SetStateAction } from 'react'
import type { Tab } from '../../shared/types/navigation'

type Options = {
  tab: Tab
  sessionId: string
  feedFilter: string
  searchKey: string
  feedViewRef: RefObject<HTMLDivElement | null>
  setSearchHasScrolled: Dispatch<SetStateAction<boolean>>
  pathname: string
  search: string
  getPostIdFromPath: (pathname: string) => number | null
  setActivePostId: Dispatch<SetStateAction<number | null>>
}

/** Restores the Feed list when returning from a post detail or another tab. */
export function useFeedRouteLifecycle({
  tab, sessionId, feedFilter, searchKey, feedViewRef, setSearchHasScrolled,
  pathname, search, getPostIdFromPath, setActivePostId,
}: Options) {
  const id = getPostIdFromPath(pathname) ?? Number(new URLSearchParams(search).get('post'))
  const postId = Number.isSafeInteger(id) && id > 0 ? id : null
  const listVisible = tab === 'feed' && postId === null
  const scrollScope = JSON.stringify([sessionId, feedFilter, searchKey])
  const scrollPosition = useRef<{ scope: string; top: number } | null>(null)

  const rememberFeedScroll = useCallback((top: number) => {
    scrollPosition.current = { scope: scrollScope, top }
    if (searchKey && top > 0) setSearchHasScrolled(true)
  }, [scrollScope, searchKey, setSearchHasScrolled])

  useLayoutEffect(() => {
    const view = feedViewRef.current
    if (!listVisible || !view) return
    const saved = scrollPosition.current
    const top = saved?.scope === scrollScope ? saved.top : 0
    view.scrollTop = top
    setSearchHasScrolled(Boolean(searchKey) && top > 0)
  }, [listVisible, scrollScope, searchKey, feedViewRef, setSearchHasScrolled])

  useEffect(() => {
    if (tab === 'feed') setActivePostId(postId)
  }, [tab, postId, setActivePostId])

  return rememberFeedScroll
}