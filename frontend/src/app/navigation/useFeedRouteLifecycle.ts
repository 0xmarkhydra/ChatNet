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
  historyKey?: string
  getPostIdFromPath: (pathname: string) => number | null
  setActivePostId: Dispatch<SetStateAction<number | null>>
}

type Snapshot = { top: number; anchorId: string | null; offset: number }

/** Capture the visible post rather than relying solely on absolute scroll pixels. */
function capture(container: HTMLDivElement): Snapshot {
  const top = container.getBoundingClientRect().top
  const anchor = Array.from(container.querySelectorAll<HTMLElement>('[data-post-id]'))
    .find(node => node.getBoundingClientRect().bottom > top)
  return { top: container.scrollTop, anchorId: anchor?.dataset.postId ?? null,
    offset: anchor ? anchor.getBoundingClientRect().top - top : 0 }
}

function restore(container: HTMLDivElement, snapshot: Snapshot): boolean {
  const anchor = snapshot.anchorId && Array.from(container.querySelectorAll<HTMLElement>('[data-post-id]'))
    .find(node => node.dataset.postId === snapshot.anchorId)
  const target = anchor
    ? container.scrollTop + anchor.getBoundingClientRect().top - container.getBoundingClientRect().top - snapshot.offset
    : snapshot.top
  // Browsers can round fractional scroll coordinates. Do not repeatedly write
  // sub-pixel corrections or fight native scroll anchoring after restoration.
  if (Math.abs(container.scrollTop - target) > 0.5) container.scrollTop = target
  return Boolean(anchor) && Math.abs(container.scrollTop - target) <= 0.5
}

/** Keep scroll snapshots for list visits only; detail pages must not overwrite them. */
export function useFeedRouteLifecycle({
  tab, feedFilter, searchKey, feedViewRef, setSearchHasScrolled,
  pathname, search, historyKey, sessionId, getPostIdFromPath, setActivePostId,
}: Options) {
  const snapshots = useRef(new Map<string, Snapshot>())
  const scope = useRef(sessionId)
  const routeId = getPostIdFromPath(pathname)
  const legacyId = Number(new URLSearchParams(search).get('post'))
  const listActive = tab === 'feed' && routeId === null && !(Number.isSafeInteger(legacyId) && legacyId > 0)
  const key = listActive ? JSON.stringify([historyKey ?? pathname, search, feedFilter, searchKey]) : null

  useLayoutEffect(() => {
    if (scope.current !== sessionId) {
      snapshots.current.clear()
      scope.current = sessionId
    }
    if (!key) {
      setSearchHasScrolled(false)
      return
    }
    const container = feedViewRef.current
    if (!container) return
    const saved = snapshots.current.get(key)
    const restored = saved ? restore(container, saved) : false
    if (!saved) container.scrollTop = 0
    setSearchHasScrolled(Boolean(searchKey) && container.scrollTop > 0)
    const remember = () => {
      snapshots.current.delete(key)
      snapshots.current.set(key, capture(container))
      while (snapshots.current.size > 50) {
        const oldest = snapshots.current.keys().next().value
        if (oldest === undefined) break
        snapshots.current.delete(oldest)
      }
    }
    let observer: ResizeObserver | undefined
    let mutation: MutationObserver | undefined
    let deadline: number | undefined
    const stopRestoring = () => {
      observer?.disconnect()
      mutation?.disconnect()
      if (deadline !== undefined) window.clearTimeout(deadline)
    }
    if (!restored && saved?.anchorId && typeof MutationObserver !== 'undefined') {
      const retry = () => {
        if (!container.isConnected) return
        if (restore(container, saved)) stopRestoring()
      }
      deadline = window.setTimeout(stopRestoring, 1500)
      mutation = new MutationObserver(retry)
      mutation.observe(container, { childList: true, subtree: true })
      if (typeof ResizeObserver !== 'undefined') {
        observer = new ResizeObserver(retry)
        if (container.firstElementChild) observer.observe(container.firstElementChild)
      }
    }
    const interrupt = () => stopRestoring()
    container.addEventListener('pointerdown', interrupt, { passive: true })
    container.addEventListener('wheel', interrupt, { passive: true })
    container.addEventListener('touchstart', interrupt, { passive: true })
    container.addEventListener('keydown', interrupt)
    if (!saved || restored) remember()
    container.addEventListener('scroll', remember, { passive: true })
    return () => {
      stopRestoring()
      container.removeEventListener('pointerdown', interrupt)
      container.removeEventListener('wheel', interrupt)
      container.removeEventListener('touchstart', interrupt)
      container.removeEventListener('keydown', interrupt)
      container.removeEventListener('scroll', remember)
      // Route commits can already have changed the scrollport geometry here.
      // Preserve the last live snapshot rather than measuring the outgoing layout.
    }
  }, [key, sessionId, searchKey, feedViewRef, setSearchHasScrolled])

  useEffect(() => {
    if (tab !== 'feed') return
    const id = routeId ?? legacyId
    setActivePostId(Number.isSafeInteger(id) && id > 0 ? id : null)
  }, [tab, routeId, legacyId, setActivePostId])

  return useCallback((top: number) => {
    if (listActive && searchKey && top > 0) setSearchHasScrolled(true)
  }, [listActive, searchKey, setSearchHasScrolled])
}
