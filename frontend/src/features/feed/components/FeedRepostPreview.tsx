import { useUiTranslation } from '@/shared/i18n/locale'
import { Repeat2 } from 'lucide-react'
import { userLabel } from '../../../shared/utils/userLabel'
import UserAvatar from '../../../shared/ui/UserAvatar'
import MediaAttachmentsView from '../../../shared/ui/MediaAttachmentsView'
import { parsePostExtras } from '../utils/postExtras'
import type { Post } from '../types'

export default function FeedRepostPreview({ post, onOpen }: { post: Post; onOpen: (id: number) => void }) {
  const trUi = useUiTranslation()
  const original = post.originalPost
  if (!original) return null
  const author = userLabel(original.authorDisplayName, original.author)
  const { caption } = parsePostExtras(original.content)
  return (
    <div className="feed-repost-preview my-2 min-w-0">
      <div className="min-w-0 overflow-hidden rounded-xl border border-border bg-card">
        {Boolean(original.attachments?.length) && (
          <div className="min-w-0 overflow-hidden [&_.media-attachments]:m-0! [&_.media-attachments]:w-full! [&_.media-attachments]:max-w-none! [&_.media-attachments]:rounded-none! [&_.media-item]:rounded-none! [&_.media-image-button]:rounded-none! [&_img]:rounded-none! [&_video]:rounded-none! [&_.media-count-1_img]:h-auto! [&_.media-count-1_img]:max-h-[440px]! [&_.media-count-1_img]:object-contain!">
            <MediaAttachmentsView items={original.attachments} onImageClick={() => onOpen(original.id)} />
          </div>
        )}
        <div className="grid min-w-0 gap-2 p-3">
          <button type="button" className="flex w-full min-w-0 items-center gap-2 rounded-lg border-0! bg-transparent! p-0! text-left text-foreground shadow-none! hover:text-primary hover:underline focus-visible:outline-2 focus-visible:outline-ring"
            aria-label={trUi('common.ui.openOriginalPost', { v1: author })} onClick={() => onOpen(original.id)}>
            <UserAvatar username={original.author} name={author} className="avatar size-9! basis-9! shrink-0! rounded-full!" />
            <span className="grid min-w-0 flex-1 gap-0.5">
              <strong className="truncate text-sm font-semibold">{author}</strong>
              <span className="flex items-center gap-1 text-xs font-normal text-muted-foreground"><Repeat2 size={13} aria-hidden="true" />{trUi('feed.originalPost')}</span>
            </span>
          </button>
          {caption && <div className="min-w-0">
            <p className="m-0 line-clamp-5 whitespace-pre-wrap break-words text-sm text-foreground">{caption}</p>
            {(caption.length > 350 || caption.split('\n').length > 5) && (
              <button type="button" className="mt-1 min-h-8 border-0! bg-transparent! p-0! text-sm font-medium text-primary hover:underline" onClick={() => onOpen(original.id)}>{trUi('common.seeMore')}</button>
            )}
          </div>}
        </div>
      </div>
    </div>
  )
}