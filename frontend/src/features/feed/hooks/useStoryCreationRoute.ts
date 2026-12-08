import { useCallback, useContext, useLayoutEffect, useRef, type Dispatch, type SetStateAction } from 'react'
import { useLocation, useNavigate, type Location } from 'react-router-dom'
import { StoryNavigationContext } from './useStoryViewerRoute'
import type { StoryDraft } from '../types'

const chooser: StoryDraft = { kind: 'choose' }

export function isStoryCreationPath(path: string): boolean {
  return /^\/stories\/create(?:\/(?:media|text))?\/?$/.test(path)
}

/** Keep the exact Feed/Profile location (including filter, hash and location key)
 * under the composer, just as a Story viewer does. Do not trust malformed history state.
 */
export function storyCreationBackground(location: Location): Location | undefined {
  if (!isStoryCreationPath(location.pathname)) return undefined
  const background: unknown = location.state?.storyCreationBackground
  if (!background || typeof background !== 'object') return undefined
  const value = background as Partial<Location>
  if (typeof value.pathname !== 'string' || !value.pathname.startsWith('/') ||
      value.pathname.startsWith('//') || /[\\\u0000-\u001f\u007f]/.test(value.pathname) ||
      value.pathname.startsWith('/stories/') ||
      typeof value.search !== 'string' || typeof value.hash !== 'string' || typeof value.key !== 'string') return undefined
  return value as Location
}

/** URL owns visibility. Local state owns editor contents, never modal visibility.
 * Do not clear the local draft until the composer route has actually been left:
 * React Router may commit navigation in a transition after a click handler ends.
 */
export function useStoryCreationRoute(
  storedDraft: StoryDraft | null,
  setStoredDraft: Dispatch<SetStateAction<StoryDraft | null>>,
) {
  const fallbackLocation = useLocation()
  const fallbackNavigate = useNavigate()
  const navigation = useContext(StoryNavigationContext)
  const location = navigation?.location ?? fallbackLocation
  const navigate = navigation?.navigate ?? fallbackNavigate
  const open = isStoryCreationPath(location.pathname)
  const storyDraft = open ? storedDraft ?? chooser : null
  const previousOpen = useRef(open)
  const closingKey = useRef<string | null>(null)
  const current = useRef({ location, navigate, storyDraft, setStoredDraft })

  useLayoutEffect(() => {
    current.current = { location, navigate, storyDraft, setStoredDraft }
    if (previousOpen.current && !open) setStoredDraft(null)
    previousOpen.current = open
    if (!open || closingKey.current !== location.key) closingKey.current = null
  }, [location, navigate, storyDraft, setStoredDraft, open])

  const setStoryDraft: Dispatch<SetStateAction<StoryDraft | null>> = useCallback(next => {
    const { location, navigate, storyDraft, setStoredDraft } = current.current
    const open = isStoryCreationPath(location.pathname)
    if (open && closingKey.current === location.key) return
    const draft = typeof next === 'function' ? next(storyDraft) : next
    if (draft === null) {
      if (!open) return
      closingKey.current = location.key
      if (storyCreationBackground(location)) navigate(-1)
      else navigate('/', { replace: true })
      return
    }
    const path = draft.kind === 'choose' ? '/stories/create' : '/stories/create/' + draft.kind
    setStoredDraft(draft)
    if (path !== location.pathname) {
      navigate(path, {
        replace: open,
        state: open ? location.state : { storyCreationBackground: location },
        preventScrollReset: true,
      })
    }
  }, [])
  return { storyDraft, setStoryDraft }
}
