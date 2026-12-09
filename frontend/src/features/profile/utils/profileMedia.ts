import type { Post } from '../../feed'
import type { MediaAttachment } from '../../../shared/utils/media'

export type ProfileMediaItem = { postId: number; attachment: MediaAttachment; index: number }

/** Select media from the already authorized timeline, preserving original attachment indices. */
export function selectProfileMedia(posts: readonly Post[], kind?: 'image' | 'video'): ProfileMediaItem[] {
  return posts.flatMap(post => (post.attachments ?? []).flatMap((attachment, index) =>
    (attachment.kind === 'image' || attachment.kind === 'video') &&
    (!kind || attachment.kind === kind) && Boolean(attachment.url?.trim())
      ? [{ postId: post.id, attachment, index }]
      : [],
  ))
}
