import { useUiTranslation, useUiLocale, formatUiRelativeTime } from '@/shared/i18n/locale'
import PostLocationTag from './PostLocationTag'
import { PublicPostSnapBadge } from './PublicPostSnapBadge'
import { useEffect, useId, useLayoutEffect, useRef, useState, type ReactNode, type CSSProperties } from 'react'
import { ArrowLeft, ArrowDownUp, ChevronDown, ChevronRight, X } from 'lucide-react'
import FeedRepostAction from './FeedRepostAction'
import FeedRepostPreview from './FeedRepostPreview'
import { PostCardToolbar } from './PostCardSections'
import type { Post, CommentSortOrder, FeedComment } from '../types'
import { FeedText } from './FeedDiscussion'
import ReactionParticipantsDialog from '../../../shared/ui/ReactionParticipantsDialog'
import { CommentDetailControls } from './commentDetailControls'
import { CommentComposerTarget } from './commentComposerTarget'
import FeedPostActions from './FeedPostActions'
import PostExtrasView from './PostExtrasView'
import { parsePostExtras } from '../utils/postExtras'
import UserAvatar from '../../../shared/ui/UserAvatar'
import PostMediaAttachments from './PostMediaAttachments'
import { userLabel } from '../../../shared/utils/userLabel'
import { API } from '../../../shared/lib/config'
import type { ToastKind } from '../../../shared/utils/toast'
import { ModalPortalContext } from '../../../shared/ui/modalPortalContext'
import { DropdownMenu, DropdownMenuTrigger, DropdownMenuContent, DropdownMenuRadioGroup, DropdownMenuRadioItem } from '../../../shared/ui/dropdown-menu'

const postActions = 'post-comments-post-actions mt-1.25 grid grid-cols-3 items-center gap-ui-1 min-h-12 pt-ui-1 border-t border-border text-ui-label whitespace-nowrap'

type SortOrder = CommentSortOrder

type Props = {
  post: Post
  pageMode?: boolean
  detailCommentId?: number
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
  pageMode = false, detailCommentId, post, onClose, username, ownDisplayName, token, targetLanguage, likeBusy,
  request, onLike, onReactionUsers, onUpdated, onDeleted, onFeedback, onAuthorOpen, onEditPost, taggedNames,
  sortOrder, onSortChange, children, onRepostChanged, onRepostRemoved, onOpenOriginal, onShareToChat,
}: Props) {
  const trUi = useUiTranslation()
  const locale = useUiLocale()

  const dialog = useRef<HTMLDialogElement>(null)
  const scrollContainer = useRef<HTMLDivElement>(null)
  const sortHeader = useRef<HTMLElement>(null)
  const scrollPositions = useRef<Partial<Record<SortOrder, number>>>({})
  const restoreScroll = useRef<SortOrder | null>(null)
  function changeSort(value: SortOrder) {
    if (value === sortOrder) return
    if (scrollContainer.current) scrollPositions.current[sortOrder] = scrollContainer.current.scrollTop
    restoreScroll.current = value
    onSortChange(value)
  }
  useLayoutEffect(() => {
    if (restoreScroll.current !== sortOrder) return
    restoreScroll.current = null
    const container = scrollContainer.current
    if (!container) return
    const header = sortHeader.current
    const start = header ? container.scrollTop + header.getBoundingClientRect().top - container.getBoundingClientRect().top : 0
    container.scrollTop = scrollPositions.current[sortOrder] ?? Math.max(0, start)
  }, [sortOrder])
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
  }, [pageMode])
  const [activityCommentId, setActivityCommentId] = useState<number | null>(null)
  const activityComment = post.comments?.find(comment => comment.id === activityCommentId)
  const [composerHeight, setComposerHeight] = useState(0)
  useEffect(() => {
    if (!pageMode || !composerTarget) return
    const measure = () => setComposerHeight(composerTarget.getBoundingClientRect().height)
    const observer = new ResizeObserver(measure)
    observer.observe(composerTarget)
    measure()
    return () => observer.disconnect()
  }, [pageMode, composerTarget])
  const authorName = userLabel(post.author === username ? (ownDisplayName || post.authorDisplayName) : post.authorDisplayName, post.author)
  const commentCount = post.commentCount ?? post.comments?.length ?? 0
  const visibility = trUi(post.visibility === 'private' ? 'profile.onlyMe' : post.visibility === 'friends' ? 'contacts.friends' : 'common.public')
  const extras = parsePostExtras(post.content)

  const sortControl = (
    <DropdownMenu modal={false}>
                <DropdownMenuTrigger aria-label={trUi("common.ui.sortComments")} className="inline-flex! w-auto! min-h-9! items-center gap-1.5 rounded-ui-sm border-0! bg-transparent! p-0! text-base! font-semibold! text-foreground! hover:bg-muted!">
                  <ArrowDownUp size={18} aria-hidden="true" /> {trUi(sortOrder === 'newest' ? 'common.newest' : sortOrder === 'oldest' ? 'feed.oldest' : 'feed.engagement')} <ChevronDown size={16} aria-hidden="true" />
                </DropdownMenuTrigger>
                <DropdownMenuContent container={portalContainer} align="start">
                  <DropdownMenuRadioGroup value={sortOrder} onValueChange={value => { if (value === 'newest' || value === 'oldest' || value === 'engagement') changeSort(value) }}>
                    <DropdownMenuRadioItem value="newest">{trUi("common.newest")}</DropdownMenuRadioItem>
                    <DropdownMenuRadioItem value="oldest">{trUi('feed.oldest')}</DropdownMenuRadioItem>
                    <DropdownMenuRadioItem value="engagement">{trUi('feed.engagement')}</DropdownMenuRadioItem>
                  </DropdownMenuRadioGroup>
                </DropdownMenuContent>
              </DropdownMenu>
  )
  const body = (
    <>
      {pageMode ? <header data-slot="post-detail-header" className="sticky top-0 z-20 isolate flex w-full shrink-0 items-center gap-3 border-b border-border-subtle bg-card px-3 py-2.5 app-desktop:-mx-4 app-desktop:w-[calc(100%+--spacing(8))] app-desktop:px-4">
        <div className="mx-auto flex w-full max-w-2xl min-w-0 items-center app-desktop:px-3">
          <button type="button" className="inline-flex min-h-10 max-w-full items-center gap-3 rounded-lg border-0! bg-transparent! px-0! py-0! text-foreground hover:bg-transparent! focus-visible:ring-2 focus-visible:ring-ring" onClick={onClose} aria-label={trUi("common.ui.closePostDetails")}>
            <span className="grid size-10 shrink-0 place-items-center"><ArrowLeft size={22} aria-hidden="true"/></span>
            <span id={titleId} className="min-w-0 text-xl font-semibold leading-tight">{trUi(detailCommentId === undefined ? "feed.threadTitle" : "feed.comment")}</span>
          </button>
        </div>
      </header> : <header className="post-comments-modal-heading relative text-center shrink-0! px-14! py-4! border-b border-border">
        <h2 id={titleId} className="text-lg! font-bold! text-foreground!">{post.repostKind === 'quick' ? trUi('feed.authorReposted', { name: authorName }) : trUi('feed.authorPost', { name: authorName })}</h2>
        <button type="button" className="absolute right-3 top-1/2 -translate-y-1/2 grid size-10 place-items-center rounded-full border-0 bg-muted text-foreground hover:bg-secondary" aria-label={trUi("common.ui.closePostDetails")} onClick={onClose}><X size={22} aria-hidden="true" /></button>
      </header>}
      <div ref={pageMode ? undefined : scrollContainer} className={pageMode ? "mx-auto w-full max-w-2xl min-w-0 rounded-none border-y border-border-subtle bg-card app-mobile:flex app-mobile:flex-1 app-mobile:flex-col app-desktop:rounded-2xl app-desktop:border" : "post-comments-scroll block! min-h-0! flex-1 overflow-x-hidden! overflow-y-auto! overscroll-contain"} data-slot={pageMode ? undefined : "post-detail-scroll"}>
        <ModalPortalContext.Provider value={portalContainer}>
          <div className={detailCommentId !== undefined ? "relative pb-3" : "contents"}>
          {detailCommentId !== undefined && <span data-slot="post-ancestor-connector" aria-hidden="true" className="pointer-events-none absolute bottom-0 left-[calc(--spacing(4)+--spacing(5.5))] top-16 border-l-2 border-border-subtle" />}
          <article className={detailCommentId !== undefined ? "min-w-0 py-4 pl-4 pr-4 [&>[data-slot=ancestor-content]]:ml-14" : pageMode ? "min-w-0 p-4" : "post-comments-original overflow-visible! min-w-0 p-0!"} aria-label={trUi("feed.postContent")}>
            <header className={pageMode ? "flex min-w-0 items-center gap-3 pb-3" : "post-comments-author flex min-w-0 items-start gap-3 px-4 py-3"}>
              <UserAvatar username={post.author} name={authorName} className="post-comments-author-avatar size-11! basis-11! shrink-0 rounded-full object-cover" />
              <div className={pageMode ? "flex min-w-0 flex-1 flex-col justify-center self-center gap-1" : "post-comments-author-copy flex min-w-0 flex-1 flex-col gap-1"}>
                <div className="min-w-0 text-base leading-snug [overflow-wrap:anywhere]" data-slot="post-author-line">
                  <button type="button" className="post-comments-author-name inline! whitespace-normal! border-0! bg-transparent! bg-none! p-0! font-semibold! text-base! leading-snug! text-foreground! text-left" onClick={() => onAuthorOpen(post.author)}>{authorName}</button>
                  <PostExtrasView inline hideLocation extras={extras} onAuthorOpen={onAuthorOpen} taggedNames={taggedNames} />
                  {pageMode && <span className="ml-2 text-sm text-muted-foreground">{formatUiRelativeTime(post.createdAt, locale, trUi('feed.justNow'))}</span>}
                  <PublicPostSnapBadge post={post} />
                </div>
                {!pageMode && <div className="post-comments-meta flex flex-wrap items-center gap-x-2 text-xs text-muted-foreground"><span>{formatUiRelativeTime(post.createdAt, locale, trUi('feed.justNow'))}</span><span>{visibility}</span></div>}
                <PostLocationTag post={post} />
              </div>
              <FeedPostActions onEdit={post.repostKind === 'quick' ? undefined : onEditPost} post={post} mine={post.author === username} request={request}
                onUpdated={onUpdated} onDeleted={onDeleted} onFeedback={onFeedback} />
            </header>
            {extras.caption && (
              <div data-slot="ancestor-content" className={post.background ? `post-comments-content feed-text-background bg-${post.background}` : pageMode ? "min-w-0 text-base leading-relaxed pb-3 [&_.feed-text>p]:text-base! [&_.feed-text>p]:leading-relaxed!" : "post-comments-content min-w-0 whitespace-pre-wrap break-words text-base leading-relaxed px-4 pb-3"}>
                <FeedText inlineTranslation={pageMode} api={API} token={token} target={targetLanguage} text={extras.caption} />
              </div>
            )}
            {Boolean(post.attachments?.length) && (pageMode ? (
              <div data-slot="ancestor-content" className={post.attachments?.length === 1 && (post.attachments[0].kind === 'image' || post.attachments[0].kind === 'video') ? "min-w-0 [&_[data-slot=post-media-carousel]]:justify-center" : "min-w-0"}>
                <PostMediaAttachments post={post} layout="carousel" deferVideo />
              </div>
            ) : (
              <div className="post-comments-media min-w-0 [&_.media-attachments]:w-full [&_.media-attachments]:max-w-none [&_.media-attachments]:m-0! [&_img]:max-h-[65dvh] [&_video]:max-h-[65dvh] [&_img]:object-contain [&_video]:object-contain [&_.media-item]:rounded-none! [&_.media-image-button]:rounded-none! [&_img]:rounded-none! [&_video]:rounded-none!"><PostMediaAttachments post={post} /></div>
            ))}
            {onOpenOriginal && <FeedRepostPreview post={post} onOpen={onOpenOriginal} />}
          </article>

          {post.repostKind === 'quick' && <div className={postActions}>
            <FeedRepostAction post={post} request={request} onUpdated={onUpdated}
              onShareToChat={onShareToChat} onFeedback={onFeedback} />
          </div>}
          {post.repostKind !== 'quick' && <>
          <div className={`post-comments-post-footer border-0! px-3! py-1! ${detailCommentId !== undefined ? "ml-14" : ""}`}>
            <PostCardToolbar layout={pageMode ? "thread" : "classic"} post={post} busy={likeBusy} like={onLike} apiFetch={request}
              syncFeedPost={onUpdated} removeFeedPost={onRepostRemoved ?? onDeleted} setNotice={onFeedback}
              onRepostChanged={onRepostChanged} onShareToChat={onShareToChat}
              openPost={() => detailCommentId !== undefined ? onClose() : composerTarget?.querySelector<HTMLTextAreaElement>('textarea')?.focus()}
              onReactionUsers={value => onReactionUsers(value, portalContainer ?? undefined)} />
          </div>
          </>}
          </div>
          {post.repostKind !== 'quick' && <>
          <section className={`post-comments-thread flex flex-col min-w-0 ${pageMode ? "app-mobile:flex-1" : ""} overflow-visible! border-0! `} aria-label={trUi("common.ui.postDiscussion")}>
            {detailCommentId === undefined && (!pageMode || commentCount > 0 || post.likes > 0) && (
              <header ref={sortHeader} data-slot="post-detail-controls" className="post-comments-thread-heading flex min-w-0 items-center static! m-0! justify-between! gap-2 border-0! border-t! border-border-subtle! px-4! py-3!">
                {(!pageMode || commentCount > 0) && sortControl}
                {pageMode && post.likes > 0 && <button type="button" onClick={() => onReactionUsers(post, portalContainer ?? undefined)} className="ml-auto inline-flex! w-auto! min-w-0! items-center gap-1 border-0! bg-transparent! p-0! text-sm! font-normal! text-muted-foreground! hover:underline">{trUi("feed.viewActivity")}<ChevronRight size={16} aria-hidden="true" /></button>}
              </header>
            )}
            {pageMode && <div ref={setComposerTarget} className="border-b border-border-subtle px-4 pb-4 pt-1 [&:empty]:hidden app-mobile:fixed app-mobile:inset-x-0 app-mobile:bottom-0 app-mobile:z-40 app-mobile:border-b-0 app-mobile:border-t app-mobile:bg-card app-mobile:px-3 app-mobile:pt-2.5 app-mobile:pb-[max(--spacing(2.5),env(safe-area-inset-bottom))] app-mobile:shadow-sm" data-slot="post-detail-composer" />}
            {commentCount === 0 && detailCommentId === undefined && <p className={`post-comments-empty px-4 py-3 text-sm text-muted-foreground ${pageMode ? "app-mobile:hidden" : ""}`}>{trUi('feed.noComments')}</p>}
            {children && composerTarget && portalContainer && (
              <CommentComposerTarget.Provider value={composerTarget}>
                <CommentDetailControls.Provider value={detailCommentId === undefined ? null : { sort: sortControl, openActivity: (comment: FeedComment) => setActivityCommentId(comment.id) }}>{children}</CommentDetailControls.Provider>
              </CommentComposerTarget.Provider>
            )}
            {pageMode && <div aria-hidden="true" className="min-h-24 shrink-0 flex-1" data-slot="thread-end-space" />}
          </section>
          </>}
        </ModalPortalContext.Provider>
      </div>
      {!pageMode && post.repostKind !== 'quick' && <div ref={setComposerTarget} className="post-comments-composer relative! z-10 shrink-0! border-l-0! border-t! border-border bg-card! [&:empty]:hidden" data-slot="post-detail-composer" />}
      {activityComment && <ReactionParticipantsDialog kind="comment" id={activityComment.id} postId={post.id}
        reactions={[{ emoji: '❤️', count: activityComment.likes ?? 0 }]} request={request}
        portalContainer={portalContainer ?? undefined} onClose={() => setActivityCommentId(null)} onAuthorOpen={onAuthorOpen} />}
      <div ref={setPortalContainer} className="absolute inset-0 pointer-events-none [&>*]:pointer-events-auto" />
    </>
  )
  return pageMode ? <div ref={scrollContainer} className="relative flex min-h-0 flex-1 flex-col overflow-y-auto bg-background app-mobile:bg-card px-0 app-mobile:pb-[var(--post-composer-height,0px)] app-mobile:scroll-pb-[var(--post-composer-height,0px)] app-desktop:px-4" style={{ "--post-composer-height": `${composerHeight}px` } as CSSProperties} data-slot="post-detail-scroll" aria-labelledby={titleId}>{body}</div> : <dialog ref={dialog} className="post-comments-page fixed inset-0 m-auto w-full max-w-2xl max-h-[calc(100dvh-24px)] h-[calc(100dvh-24px)] overflow-hidden rounded-2xl border border-border bg-card [&[open]]:flex [&[open]]:flex-col" aria-labelledby={titleId} onCancel={event => { event.preventDefault(); onClose() }} onClick={event => { if (event.target === event.currentTarget) onClose() }}>{body}</dialog>
}