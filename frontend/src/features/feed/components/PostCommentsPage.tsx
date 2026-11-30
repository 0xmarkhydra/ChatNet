import { useUiTranslation, useUiLocale, formatUiRelativeTime } from '@/shared/i18n/locale'
import PostLocationTag from './PostLocationTag'
import { useEffect, useId, useRef, useState, type ReactNode } from 'react'
import { ChevronDown, X } from 'lucide-react'
import FeedRepostAction from './FeedRepostAction'
import FeedRepostPreview from './FeedRepostPreview'
import { PostCardToolbar } from './PostCardSections'
import type { Post } from '../types'
import { FeedText } from './FeedDiscussion'
import { CommentComposerTarget } from './commentComposerTarget'
import FeedPostActions from './FeedPostActions'
import PostExtrasView from './PostExtrasView'
import { parsePostExtras } from '../utils/postExtras'
import UserAvatar from '../../../shared/ui/UserAvatar'
import MediaAttachmentsView from '../../../shared/ui/MediaAttachmentsView'
import { userLabel } from '../../../shared/utils/userLabel'
import { API } from '../../../shared/lib/config'
import type { ToastKind } from '../../../shared/utils/toast'
import { ModalPortalContext } from '../../../shared/ui/modalPortalContext'

const postActions = 'post-comments-post-actions mt-1.25 grid grid-cols-3 items-center gap-ui-1 min-h-12 pt-ui-1 border-t border-border text-ui-label whitespace-nowrap'

type SortOrder = 'newest' | 'oldest'

type Props = {
  post: Post
  onClose: () => void
  username: string
  ownDisplayName?: string
  token: string
  targetLanguage: string
  likeBusy: boolean
  request: (path: string, init?: RequestInit) => Promise<Response>
  onLike: (post: Post, emoji?: string) => Promise<void>
  onReactionUsers: (post: Post, portalContainer?: HTMLElement) => void
  onShareToChat?: (url: string) => void
  onRepostChanged?: () => void
  onRepostRemoved?: (id: number) => void
  onOpenOriginal?: (id: number) => void
  onUpdated: (post: Post) => void
  onDeleted: (id: number) => void
  onFeedback: (message: string, kind?: ToastKind) => void
  onAuthorOpen: (username: string) => void
  onEditPost?: (post: Post) => void
  taggedNames?: Record<string, string>
  sortOrder: SortOrder
  onSortChange: (value: SortOrder) => void
  children: ReactNode
}

export default function PostCommentsPage({
  post, onClose, username, ownDisplayName, token, targetLanguage, likeBusy,
  request, onLike, onReactionUsers, onUpdated, onDeleted, onFeedback, onAuthorOpen, onEditPost, taggedNames,
  sortOrder, onSortChange, children, onRepostChanged, onRepostRemoved, onOpenOriginal, onShareToChat,
}: Props) {
  const trUi = useUiTranslation()
  const locale = useUiLocale()

  const dialog = useRef<HTMLDialogElement>(null)
  const titleId = useId()
  const [portalContainer, setPortalContainer] = useState<HTMLDivElement | null>(null)
  const [composerTarget, setComposerTarget] = useState<HTMLDivElement | null>(null)
  useEffect(() => {
    const element = dialog.current
    if (!element) return
    const previous = document.activeElement
    element.showModal()
    return () => {
      element.close()
      if (previous instanceof HTMLElement && previous.isConnected) previous.focus({ preventScroll: true })
    }
  }, [])
  const authorName = userLabel(post.author === username ? (ownDisplayName || post.authorDisplayName) : post.authorDisplayName, post.author)
  const commentCount = post.comments?.length || 0
  const visibility = trUi(post.visibility === 'private' ? 'profile.onlyMe' : post.visibility === 'friends' ? 'contacts.friends' : 'common.public')
  const extras = parsePostExtras(post.content)

  return (
    <dialog ref={dialog} className="post-comments-page fixed inset-0 m-auto box-border max-w-none min-w-0 p-0 rounded-2xl border border-border shadow-ui-lg w-[min(704px,calc(100%_-_24px))]! max-h-[calc(100dvh_-_24px)]! h-[calc(100dvh_-_24px)]! min-h-0! max-sm:w-full! max-sm:max-h-dvh! max-sm:h-dvh! max-sm:rounded-none! bg-card! text-foreground! overflow-hidden! [&[open]]:flex! [&[open]]:flex-col! [&::backdrop]:bg-background/75" aria-labelledby={titleId}
      onCancel={(event) => {
        if (event.target !== event.currentTarget) return
        event.preventDefault()
        onClose()
      }}
      onClick={(event) => {
        if (event.target === event.currentTarget) onClose()
      }}>
      <header className="post-comments-modal-heading relative text-center shrink-0! px-14! py-4! border-b border-border">
        <h2 id={titleId} className="text-lg! font-bold! text-foreground!">{post.repostKind === 'quick' ? trUi('feed.authorReposted', { name: authorName }) : trUi('feed.authorPost', { name: authorName })}</h2>
        <button type="button" className="absolute right-3 top-1/2 -translate-y-1/2 grid size-10 place-items-center rounded-full border-0 bg-muted text-foreground hover:bg-secondary" aria-label={trUi("common.ui.closePostDetails")} onClick={onClose}><X size={22} aria-hidden="true" /></button>
      </header>
      <div className="post-comments-scroll block! min-h-0! flex-1 overflow-x-hidden! overflow-y-auto! overscroll-contain" data-slot="post-detail-scroll">
        <ModalPortalContext.Provider value={portalContainer}>

          <article className="post-comments-original overflow-visible! min-w-0 p-0!" aria-label={trUi("feed.postContent")}>
            <header className="post-comments-author flex min-w-0 items-start gap-3 px-4 py-3">
              <UserAvatar username={post.author} name={authorName} className="post-comments-author-avatar size-11! basis-11! shrink-0 rounded-full object-cover" />
              <div className="post-comments-author-copy flex min-w-0 flex-1 flex-col gap-1">
                <div className="min-w-0 text-base leading-snug [overflow-wrap:anywhere]" data-slot="post-author-line">
                  <button type="button" className="post-comments-author-name inline! whitespace-normal! border-0! bg-transparent! bg-none! p-0! font-bold text-foreground! text-left" onClick={() => onAuthorOpen(post.author)}>{authorName}</button>
                  <PostExtrasView inline extras={extras} onAuthorOpen={onAuthorOpen} taggedNames={taggedNames} />
                </div>
                <div className="post-comments-meta flex flex-wrap items-center gap-x-2 text-xs text-muted-foreground"><span>{formatUiRelativeTime(post.createdAt, locale, trUi('feed.justNow'))}</span><span>{visibility}</span></div>
                {post.visibility === 'public' && post.publishLocation && <PostLocationTag post={post} />}
              </div>
              <FeedPostActions onEdit={post.repostKind === 'quick' ? undefined : onEditPost} post={post} mine={post.author === username} request={request}
                onUpdated={onUpdated} onDeleted={onDeleted} onFeedback={onFeedback} />
            </header>
            {extras.caption && (
              <div className={post.background ? `post-comments-content feed-text-background bg-${post.background}` : "post-comments-content min-w-0 whitespace-pre-wrap break-words text-base leading-relaxed px-4 pb-3"}>
                <FeedText api={API} token={token} target={targetLanguage} text={extras.caption} />
              </div>
            )}
            {Boolean(post.attachments?.length) && (
              <div className="post-comments-media min-w-0 [&_.media-attachments]:w-full [&_.media-attachments]:max-w-none [&_.media-attachments]:m-0! [&_img]:max-h-[65dvh] [&_video]:max-h-[65dvh] [&_img]:object-contain [&_video]:object-contain [&_.media-item]:rounded-none! [&_.media-image-button]:rounded-none! [&_img]:rounded-none! [&_video]:rounded-none!"><MediaAttachmentsView items={post.attachments} /></div>
            )}
            {onOpenOriginal && <FeedRepostPreview post={post} onOpen={onOpenOriginal} />}
          </article>

          {post.repostKind === 'quick' && <div className={postActions}>
            <FeedRepostAction post={post} request={request} onUpdated={onUpdated}
              onShareToChat={onShareToChat} onFeedback={onFeedback} />
          </div>}
          {post.repostKind !== 'quick' && <>
          <div className="post-comments-post-footer border-0! px-3! py-1!">
            <PostCardToolbar post={post} busy={likeBusy} like={onLike} apiFetch={request}
              syncFeedPost={onUpdated} removeFeedPost={onRepostRemoved ?? onDeleted} setNotice={onFeedback}
              onRepostChanged={onRepostChanged} onShareToChat={onShareToChat}
              openPost={() => composerTarget?.querySelector<HTMLTextAreaElement>('textarea')?.focus()}
              onReactionUsers={value => onReactionUsers(value, portalContainer ?? undefined)} />
          </div>

          <section className="post-comments-thread flex flex-col min-w-0 overflow-visible! border-0!" aria-label={trUi("common.ui.postDiscussion")}>
            <header className="post-comments-thread-heading flex items-center static! m-0! justify-start! border-0! px-4! py-1!">
              <label className="post-comments-sort relative inline-flex items-center [&_select]:appearance-none [&_select]:min-h-9 [&_select]:border-0! [&_select]:bg-transparent! [&_select]:p-0! [&_select]:pr-6! [&_select]:text-sm! [&_select]:font-semibold! [&_select]:text-muted-foreground!">
                <select aria-label={trUi("common.ui.sortComments")} value={sortOrder} onChange={event => onSortChange(event.target.value as SortOrder)}>
                  <option value="newest">{trUi("common.newest")}</option>
                  <option value="oldest">{trUi('feed.oldest')}</option>
                </select>
                <ChevronDown size={14} className="pointer-events-none absolute right-1" aria-hidden="true" />
              </label>
            </header>
            {commentCount === 0 && <p className="post-comments-empty px-4 py-3 text-sm text-muted-foreground">{trUi('feed.noComments')}</p>}
            {children && composerTarget && portalContainer && (
              <CommentComposerTarget.Provider value={composerTarget}>{children}</CommentComposerTarget.Provider>
            )}
          </section>
          </>}
        </ModalPortalContext.Provider>
      </div>
      {post.repostKind !== 'quick' && <div ref={setComposerTarget} className="post-comments-composer relative! z-10 shrink-0! border-l-0! border-t! border-border bg-card! [&:empty]:hidden" data-slot="post-detail-composer" />}
      <div ref={setPortalContainer} className="post-comments-portals absolute! inset-0! pointer-events-none [&>*]:pointer-events-auto" />
    </dialog>
  )
}