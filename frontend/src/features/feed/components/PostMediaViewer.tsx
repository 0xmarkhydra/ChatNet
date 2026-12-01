import { useState } from 'react'
import MediaViewer from '../../../shared/ui/MediaViewer'
import type { Post } from '../types'
import { usePostMediaRoute } from './PostMediaRouteProvider'

/** Mounted once in the authenticated layout, not in a card or detail page. */
export default function PostMediaViewer() {
  const { media, initialIndex, close } = usePostMediaRoute()
  return media ? <ActivePostMedia key={media.post.id + ':' + media.background.key} post={media.post} initialIndex={initialIndex} close={close} /> : null
}

function ActivePostMedia({ post, initialIndex, close }: { post: Post; initialIndex: number; close: () => void }) {
  const items = (post.attachments ?? []).filter((item): item is typeof item & { url: string } => Boolean(item.url) && (item.kind === 'image' || item.kind === 'video'))
  const [index, setIndex] = useState(() => Math.max(0, Math.min(initialIndex, items.length - 1)))
  if (!items.length) return null
  return <MediaViewer variant="fullscreen" items={items} activeIndex={Math.min(index, items.length - 1)} onChange={setIndex} onClose={close} />
}