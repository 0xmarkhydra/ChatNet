import { createContext, useCallback, useContext, useEffect, useMemo, useState, useRef, useLayoutEffect, type ReactNode } from 'react'
import { useLocation, useNavigate, type Location } from 'react-router-dom'
import { feedCommentIdFromPath, feedCommentPath, feedPostIdFromPath, feedPostMediaPath, feedPostPath, isFeedPostMediaPath } from '../../../shared/utils/feedPostPath'
import type { Post } from '../types'

type OpenMedia = { post: Post; index: number; background: Location }
type MediaRouteContextValue = {
  background: Location | undefined
  routePostId: number | null
  show: (post: Post | null) => void
  media: OpenMedia | null
  initialIndex: number
  close: () => void
}
type OpenPostMedia = (post: Post, index: number) => void
const OpenMediaContext = createContext<OpenPostMedia | null>(null)
export function useOpenPostMedia() {
  const open = useContext(OpenMediaContext)
  if (!open) throw new Error('PostMediaRouteProvider is missing')
  return open
}

const MediaRouteContext = createContext<MediaRouteContextValue | null>(null)

export function usePostMediaRoute() {
  const context = useContext(MediaRouteContext)
  if (!context) throw new Error('PostMediaRouteProvider is missing')
  return context
}

export function useRoutedPostMedia({ activePost, routedPost, feedRoutePostId, isFeed }: {
  activePost: Post | null
  routedPost: Post | null
  feedRoutePostId: number
  isFeed: boolean
}) {
  const location = useLocation()
  const navigate = useNavigate()
  const { routePostId, background, show } = usePostMediaRoute()

  useEffect(() => {
    show(!background && routePostId !== null && activePost?.id === routePostId ? activePost : null)
  }, [background, routePostId, activePost, show])

  useEffect(() => {
    if (background || !routedPost || feedRoutePostId !== routedPost.id || !isFeed) return
    const commentId = feedCommentIdFromPath(location.pathname)
    const comment = commentId === null ? undefined : routedPost.comments?.find(item => item.id === commentId)
    if (commentId !== null && !comment) return
    const canonical = comment
      ? feedCommentPath(routedPost.id, comment.id, comment.author)
      : isFeedPostMediaPath(location.pathname)
        ? feedPostMediaPath(routedPost.id, routedPost.author)
        : feedPostPath(routedPost.id, routedPost.author)
    if (location.pathname !== canonical) {
      navigate({ pathname: canonical, search: location.search, hash: location.hash }, {
        replace: true,
        state: location.state,
      })
    }
  }, [routedPost, feedRoutePostId, isFeed, location, navigate, background])
}

export function PostMediaRouteProvider({ children }: { children: ReactNode }) {
  const location = useLocation()
  const navigate = useNavigate()
  const [opened, setOpened] = useState<OpenMedia | null>(null)
  const [loaded, setLoaded] = useState<Post | null>(null)
  const routePostId = isFeedPostMediaPath(location.pathname) ? feedPostIdFromPath(location.pathname) : null
  const current = opened?.post.id === routePostId && location.state?.postMediaBackgroundKey === opened.background.key ? opened : null
  const background = current?.background
  const media = useMemo(() => current ?? (routePostId !== null && loaded?.id === routePostId ? { post: loaded, index: 0, background: location } : null), [current, routePostId, loaded, location])
  const navigation = useRef({ location, navigate })
  useLayoutEffect(() => { navigation.current = { location, navigate } }, [location, navigate])
  const open = useCallback((post: Post, index: number) => {
    const { location, navigate } = navigation.current
    if (isFeedPostMediaPath(location.pathname)) return
    setOpened({ post, index, background: location })
    navigate({ pathname: feedPostMediaPath(post.id, post.author), search: location.search, hash: location.hash },
      { state: { postMediaBackgroundKey: location.key, postMediaOpenedHere: true, postMediaIndex: index } })
  }, [])
  const close = useCallback(() => {
    if (current && location.state?.postMediaOpenedHere === true) { navigate(-1); return }
    if (media) navigate({ pathname: feedPostPath(media.post.id, media.post.author), search: location.search, hash: location.hash }, { replace: true })
  }, [current, location, media, navigate])
  const show = useCallback((post: Post | null) => { setLoaded(post) }, [])
  const initialIndex = current?.index ?? (Number.isSafeInteger(location.state?.postMediaIndex) ? location.state.postMediaIndex as number : 0)
  const value = useMemo(() => ({ background, routePostId, show, media, initialIndex, close }), [background, routePostId, show, media, initialIndex, close])
  return <OpenMediaContext.Provider value={open}><MediaRouteContext.Provider value={value}>{children}</MediaRouteContext.Provider></OpenMediaContext.Provider>
}