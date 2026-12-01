import MediaAttachmentsView from '../../../shared/ui/MediaAttachmentsView'
import { usePostMediaRoute } from './PostMediaRouteProvider'
import type { Post } from '../types'

export default function PostMediaAttachments({ post, layout = 'grid', deferVideo = false }: {
  post: Post
  layout?: 'grid' | 'carousel'
  deferVideo?: boolean
}) {
  const { open } = usePostMediaRoute()
  return <MediaAttachmentsView retainImageSource items={post.attachments} layout={layout} deferVideo={deferVideo}
    onImageClick={index => open(post, (post.attachments ?? []).slice(0, index).filter(item => item.url && (item.kind === 'image' || item.kind === 'video')).length)} />
}