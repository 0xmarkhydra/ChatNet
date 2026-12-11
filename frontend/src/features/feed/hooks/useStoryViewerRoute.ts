import { profilePath } from "../../../shared/utils/profilePath";
import { createContext, useContext, useCallback, useLayoutEffect, useRef, type Dispatch, type SetStateAction } from 'react'
import { useLocation, useNavigate, type Location } from 'react-router-dom'

export function storyIdFromPath(path: string): number | null {
  const match = /^\/stories\/([1-9]\d*)\/?$/.exec(path)
  const id = match ? Number(match[1]) : null
  return id !== null && Number.isSafeInteger(id) ? id : null
}

export function highlightFromPath(path: string): { username: string; id: number } | null {
  const match = /^\/stories\/highlights\/([^/]+)\/([1-9]\d*)\/?$/.exec(path)
  if (!match) return null
  try {
    const username = decodeURIComponent(match[1])
    const id = Number(match[2])
    return username && !/[\\/\u0000-\u001f]/.test(username) && Number.isSafeInteger(id) ? { username, id } : null
  } catch { return null }
}

export function storyBackground(location: Location): Location | undefined {
  const highlight = highlightFromPath(location.pathname)
  if (storyIdFromPath(location.pathname) === null && !highlight) return undefined
  const background = location.state?.storyBackground as Location | undefined
  if (!background || typeof background.pathname !== 'string' ||
      !background.pathname.startsWith('/') || background.pathname.startsWith('//') ||
      background.pathname.includes('\\') || background.pathname.startsWith('/stories/') ||
      typeof background.search !== 'string' || typeof background.hash !== 'string' ||
      typeof background.key !== 'string') return undefined
  return background
}

// The real URL must be read outside Routes' background LocationContext.
export const StoryNavigationContext = createContext<{ location: Location; navigate: ReturnType<typeof useNavigate> } | null>(null)

export function useStoryViewerRoute(highlightUsername?: string) {
  const fallbackLocation = useLocation()
  const fallbackNavigate = useNavigate()
  const navigation = useContext(StoryNavigationContext)
  const location = navigation?.location ?? fallbackLocation
  const navigate = navigation?.navigate ?? fallbackNavigate
  const routeId = (path: string) => highlightUsername === undefined ? storyIdFromPath(path) : highlightFromPath(path)?.username === highlightUsername ? highlightFromPath(path)!.id : null
  const activeStoryId = routeId(location.pathname)
  const current = useRef({ location, navigate, highlightUsername })
  useLayoutEffect(() => { current.current = { location, navigate, highlightUsername } }, [location, navigate, highlightUsername])
  const setActiveStoryId: Dispatch<SetStateAction<number | null>> = useCallback(next => {
    const { location, navigate, highlightUsername } = current.current
    const highlight = highlightFromPath(location.pathname)
    const previous = highlightUsername === undefined ? storyIdFromPath(location.pathname) : highlight?.username === highlightUsername ? highlight.id : null
    const id = typeof next === 'function' ? next(previous) : next
    if (id === previous) return
    if (id === null) {
      if (previous !== null) {
        if (storyBackground(location)) navigate(-1)
        else navigate(highlightUsername ? profilePath(highlightUsername) : '/', { replace: true })
      }
      return
    }
    if (!Number.isSafeInteger(id) || id <= 0) return
    navigate(highlightUsername ? '/stories/highlights/' + encodeURIComponent(highlightUsername) + '/' + id : '/stories/' + id, {
      replace: previous !== null,
      state: previous !== null ? location.state : { storyBackground: location },
    })
  }, [])
  const isStoryReply = highlightUsername === undefined && activeStoryId !== null &&
    location.state?.storyReplyId === activeStoryId &&
    /^\/chat\/[1-9]\d*\/?$/.test(storyBackground(location)?.pathname ?? '')
  const openStoryReply = useCallback((id: number) => {
    const { location, navigate, highlightUsername } = current.current
    if (highlightUsername !== undefined || !/^\/chat\/[1-9]\d*\/?$/.test(location.pathname) ||
      !Number.isSafeInteger(id) || id <= 0) return
    navigate('/stories/' + id, { state: { storyBackground: location, storyReplyId: id } })
  }, [])
  return { activeStoryId, setActiveStoryId, isStoryReply, openStoryReply }
}