import { createContext, useCallback, useContext, useMemo, useState, type ReactNode } from 'react'
import { useLocation, useNavigate, type Location } from 'react-router-dom'
import { feedPostIdFromPath, feedPostMediaPath, feedPostPath, isFeedPostMediaPath } from '../../../shared/utils/feedPostPath'
import type { Post } from '../types'
import MediaViewer from '../../../shared/ui/MediaViewer'

type OpenMedia = { post: Post; index: number; background: Location }
type MediaRouteContextValue = {
  background: Location | undefined
  open: (post: Post, index: number) => void
  routePostId: number | null
  show: (post: Post | null) => void
  media: OpenMedia | null
  initialIndex: number
  close: () => void
}
const MediaRouteContext = createContext<MediaRouteContextValue | null>(null)

export function usePostMediaRoute() {
  const context = useContext(MediaRouteContext)
  if (!context) throw new Error('PostMediaRouteProvider is missing')
  return context
}

export function PostMediaRouteProvider({ children }: { children: ReactNode }) {
  const location = useLocation()
  const navigate = useNavigate()
  const [opened, setOpened] = useState<OpenMedia | null>(null)
  const [loaded, setLoaded] = useState<Post | null>(null)
  const routePostId = isFeedPostMediaPath(location.pathname) ? feedPostIdFromPath(location.pathname) : null
  const current = opened?.post.id === routePostId && location.state?.postMediaBackgroundKey === opened.background.key ? opened : null
  const background = current?.background
  const media = current ?? (routePostId !== null && loaded?.id === routePostId ? { post: loaded, index: 0, background: location } : null)
  const open = useCallback((post: Post, index: number) => {
    if (isFeedPostMediaPath(location.pathname)) return
    setOpened({ post, index, background: location })
    navigate({ pathname: feedPostMediaPath(post.id, post.author), search: location.search, hash: location.hash },
      { state: { postMediaBackgroundKey: location.key, postMediaOpenedHere: true, postMediaIndex: index } })
  }, [location, navigate])
  const close = useCallback(() => {
    if (location.state?.postMediaOpenedHere === true) { navigate(-1); return }
    if (media) navigate({ pathname: feedPostPath(media.post.id, media.post.author), search: location.search, hash: location.hash }, { replace: true })
  }, [location, media, navigate])
  const show = useCallback((post: Post | null) => { setLoaded(post) }, [])
  const initialIndex = current?.index ?? (Number.isSafeInteger(location.state?.postMediaIndex) ? location.state.postMediaIndex as number : 0)
  const value = useMemo(() => ({ background, open, routePostId, show, media, initialIndex, close }), [background, open, routePostId, show, media, initialIndex, close])
  return <MediaRouteContext.Provider value={value}>{children}</MediaRouteContext.Provider>
}

/** Mounted once in the authenticated layout, not in a card or detail page. */
export function PostMediaViewer() {
  const { media, initialIndex, close } = usePostMediaRoute()
  return media ? <ActivePostMedia key={media.post.id + ':' + media.background.key} post={media.post} initialIndex={initialIndex} close={close} /> : null
}

function ActivePostMedia({ post, initialIndex, close }: { post: Post; initialIndex: number; close: () => void }) {
  const items = (post.attachments ?? []).filter((item): item is typeof item & { url: string } => Boolean(item.url) && (item.kind === 'image' || item.kind === 'video'))
  const [index, setIndex] = useState(() => Math.max(0, Math.min(initialIndex, items.length - 1)))
  if (!items.length) return null
  return <MediaViewer variant="fullscreen" items={items} activeIndex={Math.min(index, items.length - 1)} onChange={setIndex} onClose={close} />
}
