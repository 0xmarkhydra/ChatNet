import { memo, useCallback } from 'react'
import MediaAttachmentsView from '../../../shared/ui/MediaAttachmentsView'
import { useOpenPostMedia } from './PostMediaRouteProvider'
import type { Post } from '../types'

function PostMediaAttachments({ post, layout = 'grid', deferVideo = false }: {
  post: Post
  layout?: 'grid' | 'carousel'
  deferVideo?: boolean
}) {
  const open = useOpenPostMedia()
  const openImage = useCallback((index: number) => {
    const previewIndex = (post.attachments ?? []).slice(0, index).filter(item => item.url && (item.kind === 'image' || item.kind === 'video')).length
    open(post, previewIndex)
  }, [open, post])
  return <MediaAttachmentsView retainImageSource items={post.attachments} layout={layout} deferVideo={deferVideo}
    onImageClick={openImage} />
}
export default memo(PostMediaAttachments)