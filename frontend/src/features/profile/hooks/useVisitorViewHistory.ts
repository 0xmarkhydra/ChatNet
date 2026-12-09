import { useContext, useLayoutEffect, useRef, type RefObject } from 'react'
import { useLocation, useNavigationType } from 'react-router-dom'
import { SessionContext } from '../../../shared/context/SessionContext'
import type { ProfileContentTab } from '../components/profileContentTabs'

type View = { tab: ProfileContentTab; top: number; savedAt: number; pages: number; accepted: boolean }
type History = { sessionId: string; entries: Map<string, View> }
const histories = new WeakMap<object, History>()
const MAX_ENTRIES = 20
const TTL_MS = 5 * 60 * 1000
const MAX_RESTORE_PAGES = 3

// Only view metadata is retained. No post, profile, media URL or token is cached.
// The signed-in provider owns the weak key, so an unmounted account cannot
// share metadata with another provider. Session changes also clear its entries.
function historyFor(owner: object, sessionId: string): History {
  let history = histories.get(owner)
  if (!history || history.sessionId !== sessionId) {
    history = { sessionId, entries: new Map() }
    histories.set(owner, history)
  }
  return history
}

type Options = {
  username: string
  scroller: RefObject<HTMLDivElement | null>
  activeTab: ProfileContentTab
  visibleTab: ProfileContentTab
  setActiveTab: (tab: ProfileContentTab) => void
  ready: boolean
  pages: number
  accepted: boolean
}

export function useVisitorViewHistory({ username, scroller, activeTab, visibleTab, setActiveTab, ready, pages, accepted }: Options) {
  const session = useContext(SessionContext)
  const location = useLocation()
  const navigationType = useNavigationType()
  const owner = session?.sessionRef
  const sessionId = session ? String(session.session.user.id) + ':' + session.session.sessionId : ''
  const key = JSON.stringify([location.key, username])
  const restore = useRef<View | null>(null)
  const revisiting = useRef(false)
  const restorePlan = useRef<{ pages: number; accepted: boolean } | null>(null)

  useLayoutEffect(() => {
    restore.current = null
    revisiting.current = false
    restorePlan.current = null
    if (!owner || !sessionId) return
    const history = historyFor(owner, sessionId)
    const previous = navigationType === 'POP' ? history.entries.get(key) : undefined
    if (previous && Date.now() - previous.savedAt <= TTL_MS) {
      restore.current = previous
      revisiting.current = true
      restorePlan.current = { pages: previous.tab === 'about' ? 1 : Math.max(1, Math.min(MAX_RESTORE_PAGES, previous.pages)), accepted: previous.accepted }
      setActiveTab(previous.tab)
    } else {
      history.entries.delete(key)
    }
    scroller.current?.scrollTo({ top: 0, behavior: 'instant' })
  }, [owner, sessionId, key, navigationType, scroller, setActiveTab])

  useLayoutEffect(() => {
    if (!ready || !owner || !sessionId) return
    const element = scroller.current
    if (!element) return
    const history = historyFor(owner, sessionId)
    const saved = restore.current
    if (saved) {
      // Wait for the selected tab to commit, then restore without animation.
      if (activeTab !== saved.tab) return
      restore.current = null
      // Do not scroll into unloaded pages or restore an unavailable tab.
      element.scrollTo({ top: visibleTab === saved.tab && accepted === saved.accepted ? Math.min(saved.top, Math.max(0, element.scrollHeight - element.clientHeight)) : 0, behavior: 'instant' })
    }
    const remember = () => {
      // A stale listener must never write into a replacement session.
      if (histories.get(owner) !== history) return
      history.entries.delete(key)
      history.entries.set(key, { tab: visibleTab, top: Math.max(0, element.scrollTop), savedAt: Date.now(), pages, accepted })
      for (const [id, entry] of history.entries) {
        if (Date.now() - entry.savedAt > TTL_MS) history.entries.delete(id)
      }
      while (history.entries.size > MAX_ENTRIES) {
        const oldest = history.entries.keys().next().value
        if (oldest === undefined) break
        history.entries.delete(oldest)
      }
    }
    remember()
    element.addEventListener('scroll', remember, { passive: true })
    return () => element.removeEventListener('scroll', remember)
  }, [ready, owner, sessionId, key, scroller, activeTab, visibleTab, pages, accepted])

  return { revisiting, restorePlan }
}