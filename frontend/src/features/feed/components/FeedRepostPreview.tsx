import '../styles/feed-actions.css'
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
          <div className="feed-repost-media min-w-0 overflow-hidden">
            <MediaAttachmentsView items={original.attachments} maxVisible={4} onImageClick={() => onOpen(original.id)} />
          </div>
        )}
        <div className="grid min-w-0 gap-2 p-3">
          <button type="button" className="feed-repost-author border-0 bg-transparent p-0 shadow-none flex w-full min-w-0 items-center gap-2 rounded-lg text-left text-foreground hover:text-primary hover:underline focus-visible:outline-2 focus-visible:outline-ring"
            aria-label={trUi('common.ui.openOriginalPost', { v1: author })} onClick={() => onOpen(original.id)}>
            <UserAvatar username={original.author} name={author} className="feed-repost-avatar size-9 basis-9 rounded-full font-black" />
            <span className="grid min-w-0 flex-1 gap-0.5">
              <strong className="truncate text-sm font-semibold">{author}</strong>
              <span className="flex items-center gap-1 text-xs font-normal text-muted-foreground"><Repeat2 size={13} aria-hidden="true" />{trUi('feed.originalPost')}</span>
            </span>
          </button>
          {caption && <div className="min-w-0">
            <p className="m-0 line-clamp-5 whitespace-pre-wrap break-words text-sm text-foreground">{caption}</p>
            {(caption.length > 350 || caption.split('\n').length > 5) && (
              <button type="button" className="feed-repost-expand border-0 bg-transparent p-0 mt-1 min-h-8 text-sm font-medium text-primary hover:underline" onClick={() => onOpen(original.id)}>{trUi('common.seeMore')}</button>
            )}
          </div>}
        </div>
      </div>
    </div>
  )
}
