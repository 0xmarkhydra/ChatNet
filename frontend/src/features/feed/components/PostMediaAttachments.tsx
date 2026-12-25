import { memo, useCallback, useLayoutEffect, useRef } from 'react'
import MediaAttachmentsView from '../../../shared/ui/MediaAttachmentsView'
import { useOpenPostMedia } from './PostMediaRouteProvider'
import type { Post } from '../types'

function PostMediaAttachments({ post, layout = 'grid', deferVideo = false, maxVisible }: {
  post: Post
  layout?: 'grid' | 'carousel'
  deferVideo?: boolean
  maxVisible?: number
}) {
  const open = useOpenPostMedia()
  // Keep the memoized media view stable during reaction updates; opening still uses the latest committed post.
  const latestPost = useRef(post)
  useLayoutEffect(() => { latestPost.current = post }, [post])
  const openImage = useCallback((index: number) => {
    const current = latestPost.current
    const previewIndex = (current.attachments ?? []).slice(0, index).filter(item => item.url && (item.kind === 'image' || item.kind === 'video')).length
    open(current, previewIndex)
  }, [open])
  return <MediaAttachmentsView retainImageSource items={post.attachments} layout={layout} deferVideo={deferVideo} maxVisible={maxVisible}
    onImageClick={openImage} />
}
export default memo(PostMediaAttachments)