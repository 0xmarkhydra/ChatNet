import { useUiTranslation, useUiLocale, formatUiRelativeTime, formatUiDate, resolveUiCopyLocale } from '@/shared/i18n/locale'
import { userLabel } from '../../../shared/utils/userLabel'
import { useContext, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react'
import { ModalPortalContext } from '../../../shared/ui/modalPortalContext'
import { CommentComposerTarget } from './commentComposerTarget'
import { SessionContext } from '../../../shared/context/SessionContext'
import { createPortal } from 'react-dom'
import { ChevronDown, Ellipsis, SendHorizontal, ThumbsUp } from 'lucide-react'
import UserAvatar from '../../../shared/ui/UserAvatar'
import { useScopedState } from '../../../shared/hooks/useScopedState'

export type FeedComment = {
  id: number
  parentId?: number | null
  liked?: boolean
  author: string
  authorDisplayName?: string
  content: string
  createdAt: string
  updatedAt?: string | null
}

type TranslationProps = { api: string; token: string; target: string }
export type DiscussionDraft = { replyTo: FeedComment | null; drafts: Record<number, string>; sending?: boolean; error?: string }
const translationCache = new Map<string, string>()

export function FeedText({ text, api, token, target, maxLines, onExpand, mention }: TranslationProps & {
  text: string
  maxLines?: number
  onExpand?: () => void
  mention?: { username: string; label: string; onOpen: () => void }
}) {
  const trUi = useUiTranslation()

  const host = useRef<HTMLDivElement>(null)
  const mentionToken = mention ? `@${mention.username}` : ''
  const hasMention = Boolean(mentionToken && (text === mentionToken || text.startsWith(`${mentionToken} `)))
  const bodyText = hasMention ? text.slice(mentionToken.length).trimStart() : text
  const key = JSON.stringify([api, token, target, bodyText])
  const [fetched, setFetched] = useScopedState(key, '')
  const [original, setOriginal] = useScopedState(key, false)
  const [expanded, setExpanded] = useScopedState(key, false)
  const [failed, setFailed] = useScopedState(key, false)
  const [visible, setVisible] = useState(false)
  const wanted = visible && Boolean(bodyText.trim()) && Boolean(target)
  const cached = useMemo(() => wanted ? translationCache.get(key) : undefined, [wanted, key])
  const translated = fetched || cached || ''

  useEffect(() => {
    const observer = new IntersectionObserver(([entry]) => {
      if (entry.isIntersecting) {
        setVisible(true)
        observer.disconnect()
      }
    })
    if (host.current) observer.observe(host.current)
    return () => observer.disconnect()
  }, [])

  useEffect(() => {
    if (!wanted || cached) return
    const controller = new AbortController()
    let retry: ReturnType<typeof setTimeout> | undefined
    async function translate(attempt = 0) {
      try {
        // Another instance with the same text may have filled the cache since this render.
        const hit = translationCache.get(key)
        if (hit) {
          await Promise.resolve()
          if (!controller.signal.aborted) setFetched(hit)
          return
        }
        const response = await fetch(`${api}/api/translate`, {
          method: 'POST',
          headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
          body: JSON.stringify({ text: bodyText, target }),
          signal: controller.signal,
        })
        if (!response.ok) throw new Error('Translation unavailable')
        const result = await response.json() as { translatedText?: string }
        if (!result.translatedText?.trim()) throw new Error('Empty translation')
        if (controller.signal.aborted) return
        if (translationCache.size >= 200) translationCache.delete(translationCache.keys().next().value!)
        translationCache.set(key, result.translatedText)
        setFetched(result.translatedText)
      } catch {
        if (controller.signal.aborted) return
        if (attempt < 2) retry = setTimeout(() => void translate(attempt + 1), 2000 * (attempt + 1))
        else setFailed(true)
      }
    }
    void translate()
    return () => {
      controller.abort()
      clearTimeout(retry)
    }
  }, [api, token, target, bodyText, wanted, cached, key, setFetched, setFailed])

  const visibleText = translated && !original ? translated : bodyText
  const isLong = Boolean(maxLines && (
    visibleText.length > maxLines * 70 ||
    visibleText.split('\n').length > maxLines
  ))
  const clamped = Boolean(maxLines && !expanded)

  return (
    <div ref={host} className="feed-text">
      <p className={clamped ? 'feed-text-clamped m-0! whitespace-pre-wrap break-words leading-relaxed' : 'm-0! whitespace-pre-wrap break-words leading-relaxed'} style={clamped ? { WebkitLineClamp: maxLines } : undefined}>
        {hasMention && mention && <><button type="button" className="inline! border-0! bg-transparent! p-0! font-medium! text-primary! hover:underline" onClick={mention.onOpen}>{mention.label}</button>{' '}</>}{visibleText}
      </p>
      {isLong && clamped && (
        <button
          type="button"
          className="feed-text-more"
          onClick={() => onExpand ? onExpand() : setExpanded(true)}
        >{trUi("common.seeMore")}</button>
      )}
      {translated && translated !== bodyText && (
        <button type="button" className="feed-text-toggle block w-fit border-0! bg-none! bg-transparent! p-0! text-xs text-primary hover:underline" onClick={() => setOriginal(!original)}>
          {original ? trUi("calls.showTranslation") : trUi("common.ui.originalContent")}
        </button>
      )}
      {failed && <small className="feed-translation-error">Chưa dịch được. Đang hiển thị bản gốc.</small>}
    </div>
  )
}

export function FeedDiscussion({ comments, pending, submit, editor, updateEditor, currentUser, onEdit, onDelete, onReport, onLike, onAuthorOpen, variant = 'default', sortOrder = 'oldest', showComments = true, friendUsernames, onOpenPost, initialExpandedRoot, ...translation }: TranslationProps & {
  comments: FeedComment[]
  pending?: FeedComment
  submit: (content: string, parentId?: number) => Promise<void>
  editor: DiscussionDraft
  updateEditor: (value: DiscussionDraft) => void
  currentUser: string
  onEdit: (id: number, content: string) => Promise<void>
  onDelete: (id: number) => Promise<void>
  onReport: (id: number, reason: string) => Promise<void>
  onLike?: (id: number, liked: boolean) => Promise<void>
  onAuthorOpen: (username: string) => void
  variant?: 'default' | 'post-page'
  sortOrder?: 'oldest' | 'newest'
  showComments?: boolean
  friendUsernames?: ReadonlySet<string>
  onOpenPost?: (rootId?: number) => void
  initialExpandedRoot?: number
}) {
  const trUi = useUiTranslation()
  const locale = useUiLocale()

  const session = useContext(SessionContext)?.session
  const composerTarget = useContext(CommentComposerTarget)
  const modalContainer = useContext(ModalPortalContext)
  const { replyTo, drafts } = editor
  const [visibleLimit, setVisibleLimit] = useState(10)
  const loadMoreRef = useRef<HTMLDivElement>(null)
  const [expandedThreads, setExpandedThreads] = useState<Set<number>>(() => new Set(initialExpandedRoot === undefined ? [] : [initialExpandedRoot]))
  const [initialCommentIds] = useState(() => new Set(comments.map(comment => comment.id)))
  const [editingComment, setEditingComment] = useState<number | null>(null)
  const [commentOptionsId, setCommentOptionsId] = useState<number | null>(null)
  const optionsTrigger = useRef<HTMLButtonElement | null>(null)
  const optionsPanel = useRef<HTMLDivElement>(null)
  const [optionsPosition, setOptionsPosition] = useState({ top: 0, left: 0 })
  useLayoutEffect(() => {
    if (commentOptionsId === null) return
    const anchor = optionsTrigger.current?.getBoundingClientRect()
    const panel = optionsPanel.current?.getBoundingClientRect()
    if (!anchor || !panel) return
    const below = anchor.bottom + 4
    const top = below + panel.height <= window.innerHeight - 8 ? below : anchor.top - panel.height - 4
    setOptionsPosition({
      top: Math.max(8, Math.min(top, window.innerHeight - panel.height - 8)),
      left: Math.max(8, Math.min(anchor.left, document.documentElement.clientWidth - panel.width - 8)),
    })
  }, [commentOptionsId])
  useEffect(() => {
    if (commentOptionsId === null) return
    function onDismiss(event: PointerEvent) {
      if (!optionsPanel.current?.contains(event.target as Node) && !optionsTrigger.current?.contains(event.target as Node)) setCommentOptionsId(null)
    }
    function onEscape(event: KeyboardEvent) {
      if (event.key === 'Escape') {
        event.preventDefault()
        setCommentOptionsId(null)
        optionsTrigger.current?.focus()
      }
    }
    const onMove = () => setCommentOptionsId(null)
    window.addEventListener('resize', onMove)
    document.addEventListener('scroll', onMove, true)
    document.addEventListener('pointerdown', onDismiss)
    document.addEventListener('keydown', onEscape)
    return () => {
      window.removeEventListener('resize', onMove)
      document.removeEventListener('scroll', onMove, true)
      document.removeEventListener('pointerdown', onDismiss)
      document.removeEventListener('keydown', onEscape)
    }
  }, [commentOptionsId])
  const [editingText, setEditingText] = useState('')
  const [reportingComment, setReportingComment] = useState<number | null>(null)
  const [reportReason, setReportReason] = useState('Nội dung spam')
  const [commentActionBusy, setCommentActionBusy] = useState(false)
  const [commentActionError, setCommentActionError] = useState('')
  async function runAction(action: () => Promise<void>) {
    if (commentActionBusy) return
    setCommentActionBusy(true)
    setCommentActionError('')
    try { await action() }
    catch (error) { setCommentActionError(error instanceof Error ? error.message : 'Không thể thực hiện thao tác.') }
    finally { setCommentActionBusy(false) }
  }
  const sending = editor.sending ?? false
  const error = editor.error || ''
  const busy = useRef(false)
  const input = useRef<HTMLTextAreaElement>(null)
  const draftKey = replyTo?.id ?? 0
  useLayoutEffect(() => {
    if (draftKey && input.current) {
      input.current.focus()
      input.current.setSelectionRange(input.current.value.length, input.current.value.length)
    }
  }, [draftKey])
  const replyTag = replyTo?.author && replyTo.author !== currentUser ? `@${replyTo.author}` : ''
  const rawDraft = drafts[draftKey] || ''
  const draft = replyTag && (rawDraft === replyTag || rawDraft.startsWith(`${replyTag} `)) ? rawDraft.slice(replyTag.length).trimStart() : rawDraft
  const canSend = Boolean(draft.trim())
  const byID = new Map(comments.map((comment) => [comment.id, comment]))
  const rootByID = new Map<number, number>()
  const threads = new Map<number, FeedComment[]>()
  // ponytail: one visual indent keeps deep replies readable; parentId preserves the full tree.
  for (const comment of [...comments].sort((a, b) => a.id - b.id)) {
    const root = (comment.parentId && rootByID.get(comment.parentId)) || comment.id
    rootByID.set(comment.id, root)
    if (!threads.has(root)) threads.set(root, [])
    threads.get(root)!.push(comment)
  }

  const orderedThreads = [...threads].sort(([a, aComments], [b, bComments]) => {
    const dateDiff = Date.parse(aComments[0]?.createdAt || '') - Date.parse(bComments[0]?.createdAt || '')
    return (sortOrder === 'newest' ? -1 : 1) * (Number.isFinite(dateDiff) && dateDiff !== 0 ? dateDiff : a - b)
  })

  function reply(comment: FeedComment) {
    updateEditor({ drafts, replyTo: comment })
    const root = rootByID.get(comment.id)
    if (root) setExpandedThreads(current => new Set([...current, root]))
    if (replyTo?.id === comment.id) input.current?.focus()
  }

  async function send() {
    if (!canSend || busy.current || sending) return
    busy.current = true
    updateEditor({ ...editor, sending: true, error: '' })
    try {
      await submit(replyTag ? `${replyTag} ${draft.trim()}` : draft.trim(), replyTo?.id)
      updateEditor({ drafts: { ...drafts, [draftKey]: '' }, replyTo: null })
      const root = replyTo && rootByID.get(replyTo.id)
      if (root) setExpandedThreads((current) => new Set([...current, root]))
    } catch (cause) {
      updateEditor({ ...editor, sending: false,
        error: cause instanceof Error ? cause.message : 'Không gửi được bình luận. Bản nháp được giữ lại.' })
    } finally {
      busy.current = false
    }
  }

  const [commentClock, setCommentClock] = useState(() => Date.now())
  useEffect(() => {
    const timer = window.setInterval(() => setCommentClock(Date.now()), 60_000)
    return () => window.clearInterval(timer)
  }, [])

  function commentTime(value: string) {
    const minutes = Math.max(0, Math.floor((commentClock - Date.parse(value)) / 60000))
    if (!Number.isFinite(minutes) || minutes === 0 || minutes >= 10080) return formatUiRelativeTime(value, locale, trUi('feed.justNow'), commentClock)
    const unit = minutes < 60 ? 'minute' : minutes < 1440 ? 'hour' : 'day'
    const count = Math.floor(minutes / (unit === 'minute' ? 1 : unit === 'hour' ? 60 : 1440))
    return new Intl.NumberFormat(resolveUiCopyLocale(locale), { style: 'unit', unit, unitDisplay: 'short' }).format(count)
  }

  function renderCommentTime(comment: FeedComment) {
    return <><span aria-hidden="true" className="text-muted-foreground">·</span><time className="text-muted-foreground font-normal" dateTime={comment.createdAt}
      title={formatUiDate(comment.createdAt, locale, { dateStyle: 'medium', timeStyle: 'short' })}>{commentTime(comment.createdAt)}</time></>
  }

  function renderComment(comment: FeedComment) {
    const parent = comment.parentId ? byID.get(comment.parentId) : undefined
    const authorName = userLabel(comment.authorDisplayName, comment.author)
    return (
      <div className="feed-comment-row group/comment flex min-w-0 items-start gap-3" data-comment-id={comment.id}>
        {variant === 'post-page'
          ? <UserAvatar username={comment.author} name={authorName} className={comment.parentId ? "feed-comment-avatar size-8! basis-8! shrink-0! rounded-full" : "feed-comment-avatar size-10! basis-10! shrink-0! rounded-full"} />
          : <span className="feed-comment-avatar" aria-hidden="true">{authorName.slice(0, 2).toUpperCase()}</span>}
        <div className="feed-comment-body min-w-0 flex-1">
          <div className="feed-comment-bubble min-w-0 max-w-full break-words bg-transparent! p-0! text-ui-body text-foreground">
            <div className="flex flex-wrap items-baseline gap-1 text-ui-label">
            <strong className="inline! m-0!">
              {comment.author ? (
                <button type="button" className="visitor-name-link" onClick={() => onAuthorOpen(comment.author)}>{authorName}</button>
              ) : authorName}
            </strong>
            {renderCommentTime(comment)}
            <div className={`feed-comment-menu inline-flex! shrink-0 items-center ${commentOptionsId === comment.id ? "opacity-100" : "opacity-100 [@media(hover:hover)_and_(pointer:fine)]:opacity-0 [@media(hover:hover)_and_(pointer:fine)]:group-hover/comment:opacity-100 group-focus-within/comment:opacity-100"} transition-opacity motion-reduce:transition-none`}>
              <button type="button" className="inline-flex! size-6! min-h-0! min-w-0! items-center justify-center rounded-full border-0! bg-transparent! p-0! text-muted-foreground! hover:bg-muted! focus-visible:outline-2 focus-visible:outline-ring" aria-label={trUi("common.ui.commentOptions")} aria-expanded={commentOptionsId === comment.id}
                onClick={event => { optionsTrigger.current = event.currentTarget; setCommentOptionsId(current => current === comment.id ? null : comment.id) }}>
                <Ellipsis size={16} />
              </button>
              {commentOptionsId === comment.id && createPortal(
                <div ref={optionsPanel} style={optionsPosition} className="feed-comment-options" role="group" aria-label={trUi("common.ui.commentActions")}>
                  {comment.author === currentUser ? (
                    <>
                      <button type="button" disabled={commentActionBusy} onClick={() => {
                        setEditingComment(comment.id); setEditingText(comment.content); setReportingComment(null); setCommentOptionsId(null)
                      }}>{trUi("feed.editComment")}</button>
                      <button type="button" className="danger" disabled={commentActionBusy} onClick={() => {
                        setCommentOptionsId(null)
                        if (window.confirm('Xóa bình luận và các phản hồi bên dưới?')) void runAction(() => onDelete(comment.id))
                      }}>Xóa bình luận</button>
                    </>
                  ) : <button type="button" onClick={() => {
                    setReportingComment(comment.id); setEditingComment(null); setCommentOptionsId(null)
                  }}>Báo cáo bình luận</button>}
                </div>, modalContainer ?? document.body
              )}
            </div>
            </div>
            {parent && !comment.content.startsWith(`@${parent.author} `) && <small className="feed-reply-to block text-xs text-muted-foreground">{trUi("chat.reply") + ' '}{userLabel(parent.authorDisplayName, parent.author)}</small>}
            {editingComment === comment.id ? (
              <div className="feed-comment-edit">
                <textarea maxLength={1000} rows={3} value={editingText} onChange={event => setEditingText(event.target.value)} aria-label={trUi("feed.editComment")} />
                <div>
                  <button type="button" onClick={() => setEditingComment(null)}>{trUi("common.cancel")}</button>
                  <button type="button" disabled={commentActionBusy || !editingText.trim()} onClick={() => void runAction(async () => {
                    await onEdit(comment.id, editingText.trim()); setEditingComment(null)
                  })}>{trUi("common.save")}</button>
                </div>
              </div>
            ) : <FeedText {...translation} text={comment.content} maxLines={3} mention={parent?.author ? { username: parent.author, label: userLabel(parent.authorDisplayName, parent.author), onOpen: () => onAuthorOpen(parent.author) } : undefined} />}
          </div>
          <div className="feed-comment-actions flex flex-wrap items-center gap-3 mt-1 pl-0! text-ui-label text-muted-foreground">
            {variant === 'post-page' && onLike && comment.id > 0 && <>
              <button type="button" className={`inline-flex min-h-8 items-center border-0! bg-none! bg-transparent! p-0! font-medium ${comment.liked ? 'text-primary!' : 'text-muted-foreground!'}`}
                aria-label={trUi(comment.liked ? "feed.liked" : "feed.like")} aria-pressed={Boolean(comment.liked)} disabled={commentActionBusy}
                onClick={() => void runAction(() => onLike(comment.id, !comment.liked))}>
                <ThumbsUp size={16} fill={comment.liked ? 'currentColor' : 'none'} aria-hidden="true" />
              </button>
              <span aria-hidden="true">·</span>
            </>}
            <button type="button" className="min-h-8 border-0! bg-none! bg-transparent! p-0! font-medium text-muted-foreground! hover:underline" disabled={sending} onClick={() => reply(comment)} aria-label={trUi('common.ui.replyTo', { name: authorName })}>{trUi("chat.reply")}</button>

          </div>
          {reportingComment === comment.id && <div className="feed-comment-edit">
            <select aria-label={trUi("common.ui.reportCommentReason")} value={reportReason} onChange={event => setReportReason(event.target.value)}>
              {['Nội dung spam','Quấy rối hoặc xúc phạm','Lừa đảo hoặc giả mạo','Nội dung không phù hợp'].map(reason => <option key={reason}>{reason}</option>)}
            </select>
            <div><button type="button" onClick={() => setReportingComment(null)}>{trUi("common.cancel")}</button>
              <button type="button" disabled={commentActionBusy} onClick={() => void runAction(async () => {
                await onReport(comment.id, reportReason); setReportingComment(null)
              })}>{trUi("feed.sendReport")}</button></div>
          </div>}
        </div>
      </div>
    )
  }

  const inlineComposer = variant === 'post-page' && !showComments
  const roots = orderedThreads.map(([, entries]) => entries[0])
  const initialRoots = roots.filter(comment => initialCommentIds.has(comment.id))
  const newOwnRoots = inlineComposer ? roots.filter(comment => comment.author === currentUser && !initialCommentIds.has(comment.id)) : []
  const newest = (items: FeedComment[]) => [...items].sort((a, b) => Date.parse(b.createdAt) - Date.parse(a.createdAt) || b.id - a.id)[0]
  const preview = inlineComposer ? newest(initialRoots.filter(comment => friendUsernames?.has(comment.author)))
    ?? newest(initialRoots.filter(comment => comment.author === currentUser))
    ?? (friendUsernames ? newest(initialRoots) : undefined) : undefined
  const paged = showComments && Boolean(composerTarget)
  const focusedRootIndex = initialExpandedRoot === undefined ? -1 : roots.findIndex(comment => comment.id === initialExpandedRoot)
  const effectiveLimit = Math.max(visibleLimit, focusedRootIndex + 1)
  const visibleRoots = showComments ? (paged ? roots.slice(0, effectiveLimit) : roots) : [...(preview ? [preview] : []), ...newOwnRoots]
  const hasMore = paged && effectiveLimit < roots.length
  useEffect(() => {
    const sentinel = loadMoreRef.current
    if (!hasMore || !sentinel || typeof IntersectionObserver === 'undefined') return
    const scrollRoot = sentinel.closest('[data-slot="post-detail-scroll"]')
    const observer = new IntersectionObserver(([entry]) => {
      if (entry.isIntersecting) setVisibleLimit(current => Math.min(Math.max(current, effectiveLimit) + 10, roots.length))
    }, { root: scrollRoot, rootMargin: '0px 0px 240px 0px' })
    observer.observe(sentinel)
    return () => observer.disconnect()
  }, [hasMore, effectiveLimit, roots.length])
  const activeRoot = replyTo ? rootByID.get(replyTo.id) : undefined
  const pendingComment = pending && !comments.some(comment => comment.id > 0 && comment.author === pending.author && comment.content === pending.content && (comment.parentId ?? null) === (pending.parentId ?? null) && Date.parse(comment.createdAt) >= Date.parse(pending.createdAt)) ? pending : undefined
  const ownName = userLabel(session?.user.displayName || comments.find(comment => comment.author === currentUser && comment.authorDisplayName)?.authorDisplayName || (pending?.author === currentUser ? pending.authorDisplayName : undefined), currentUser)
  const detailComposer = Boolean(composerTarget && !replyTo)
  const composer = (
      <form className={replyTo ? "feed-comment-form mt-2! min-w-0 border-0! bg-transparent! shadow-none! p-0!" : detailComposer ? "feed-comment-form m-0! border-0! bg-card p-3" : "feed-comment-form m-0! p-0!"} data-slot={replyTo ? 'reply-composer' : 'comment-composer'} onSubmit={(event) => { event.preventDefault(); void send() }}>
         <div className={inlineComposer || replyTo || detailComposer ? "feed-comment-compose flex! min-w-0 items-start! gap-2! bg-transparent! p-0!" : "feed-comment-compose"}>
          {variant === 'post-page' && <UserAvatar username={currentUser} name={ownName} className={replyTo ? "feed-comment-composer-avatar size-8! basis-8! shrink-0!" : "feed-comment-composer-avatar size-9! basis-9! shrink-0!"} />}
          <div className={replyTo || detailComposer ? "flex min-w-0 flex-1 flex-col rounded-2xl bg-muted px-3 py-2 border-0! shadow-none! ring-0!" : inlineComposer ? "flex min-w-0 flex-1 items-center rounded-full bg-muted px-3" : "contents"}>
          <div className={replyTag ? "flex w-full min-w-0 flex-wrap items-baseline gap-x-2 gap-y-1" : "contents"}>
          {replyTag && replyTo && <button type="button" data-slot="reply-mention" className="static! inline-block! w-auto! h-auto! min-h-0! min-w-0! max-w-full flex-none! whitespace-normal! break-words [overflow-wrap:anywhere] text-left border-0! bg-transparent! bg-none! shadow-none! p-0! text-ui-body! leading-normal! font-bold! text-primary! hover:underline" onClick={() => onAuthorOpen(replyTo.author)}>{userLabel(replyTo.authorDisplayName, replyTo.author)}</button>}
          <textarea ref={input} className={replyTo || detailComposer ? "flex-1 basis-32 w-auto! min-w-0 min-h-10! resize-none! border-0! bg-transparent! shadow-none! ring-0! focus:ring-0! focus:shadow-none! focus:outline-none! px-0! py-1! text-ui-body! leading-normal outline-none!" : inlineComposer ? "flex-1 min-h-9! py-2! px-0! text-ui-body! leading-normal resize-none! border-0! shadow-none! ring-0! focus:ring-0! focus:shadow-none! outline-none!" : undefined} rows={variant === 'post-page' ? 1 : 2} maxLength={1000 - (replyTag ? replyTag.length + 1 : 0)} disabled={sending}
            aria-label={replyTo ? trUi('common.ui.respondTo', { name: userLabel(replyTo.authorDisplayName, replyTo.author) }) : trUi("common.ui.writeComment")}
            placeholder={replyTo ? trUi('feed.replyAs', { name: ownName }) : detailComposer ? trUi('feed.commentAs', { name: ownName }) : trUi("common.ui.writeCommentPlaceholder")}
            value={draft} onChange={(event) => updateEditor({ replyTo, drafts: { ...drafts, [draftKey]: event.target.value } })}
            onKeyDown={(event) => {
              if (event.key === 'Enter' && !event.shiftKey && !event.nativeEvent.isComposing) {
                event.preventDefault()
                void send()
              }
            }} />
          </div>
          {replyTo && <div className="flex min-w-0 items-center justify-end gap-2"><button type="button" className="static! w-auto! min-w-0! border-0! bg-transparent! bg-none! shadow-none! h-auto! min-h-0! px-2! text-ui-label! text-muted-foreground!" disabled={sending} onClick={() => updateEditor({ drafts, replyTo: null })}>{trUi("common.cancel")}</button><button type="submit" className="static! size-9! min-h-9! min-w-9! border-0! bg-transparent! bg-none! shadow-none! text-primary! disabled:opacity-40" disabled={sending || !canSend} aria-label={trUi("common.ui.sendComment")}><SendHorizontal size={20} aria-hidden="true" /></button></div>}
          {detailComposer && <div className="flex justify-end"><button type="submit" className="static! size-9! min-h-9! min-w-9! border-0! bg-transparent! bg-none! shadow-none! text-primary! disabled:text-muted-foreground!" disabled={sending || !canSend} aria-label={trUi("common.ui.sendComment")}><SendHorizontal size={20} aria-hidden="true" /></button></div>}
          {!replyTo && !detailComposer && <button className="grid size-9 shrink-0 place-items-center rounded-full border-0! bg-transparent! bg-none! p-0! text-primary! disabled:text-muted-foreground!" type="submit" disabled={sending || !canSend} aria-label={trUi("common.ui.sendComment")}>
            {variant === 'post-page' ? <SendHorizontal size={21} aria-hidden="true" /> : trUi("common.send")}
          </button>}
          </div>
        </div>
        {error && <p role="alert" className="feed-comment-error mt-2 text-sm text-danger">{error}</p>}
      </form>
  )

  function renderPendingComment() {
    if (!pendingComment) return null
    return (
      <div className="feed-comment-row outgoing-preview mb-2 flex min-w-0 items-start gap-3" data-slot="pending-comment" aria-busy="true">
        {variant === 'post-page'
          ? <UserAvatar username={pendingComment.author} name={userLabel(pendingComment.authorDisplayName, pendingComment.author)} className={pendingComment.parentId ? "feed-comment-avatar size-8! basis-8! shrink-0! rounded-full" : "feed-comment-avatar size-10! basis-10! shrink-0! rounded-full"} />
          : <span className="feed-comment-avatar" aria-hidden="true">{userLabel(pendingComment.authorDisplayName, pendingComment.author).slice(0, 2).toUpperCase()}</span>}
        <div className="feed-comment-body min-w-0 flex-1">
          <div className="feed-comment-bubble min-w-0 max-w-full break-words bg-transparent! p-0! text-ui-body text-foreground">
            <strong>{userLabel(pendingComment.authorDisplayName, pendingComment.author)}</strong>
            <p className="pending-content">{(() => {
              const parent = pendingComment.parentId ? byID.get(pendingComment.parentId) : undefined
              const tag = parent?.author ? `@${parent.author} ` : ""
              return parent && tag && pendingComment.content.startsWith(tag) ? <><strong className="font-medium! text-primary!">{userLabel(parent.authorDisplayName, parent.author)}</strong>{" "}{pendingComment.content.slice(tag.length)}</> : pendingComment.content
            })()}</p>
            <span role="status" className="text-ui-label text-muted-foreground">{trUi('feed.posting')}</span>
          </div>
        </div>
      </div>
    )
  }

  const focusedThreadRef = useRef<HTMLDivElement>(null)
  useEffect(() => {
    if (composerTarget && initialExpandedRoot !== undefined) focusedThreadRef.current?.scrollIntoView?.({ block: 'nearest' })
  }, [composerTarget, initialExpandedRoot])

  const pendingRoot = pendingComment?.parentId ? rootByID.get(pendingComment.parentId) : undefined
  const visibleReplyTarget = activeRoot !== undefined && visibleRoots.some(comment => comment.id === activeRoot)

  function renderThread(first: FeedComment) {
    const replies = threads.get(first.id)?.slice(1) ?? []
    const expanded = expandedThreads.has(first.id) || activeRoot === first.id || pendingRoot === first.id
    const toggle = () => {
      if (inlineComposer && onOpenPost) { onOpenPost(first.id); return }
      if (activeRoot === first.id || pendingRoot === first.id) return
      setExpandedThreads(current => {
        const next = new Set(current)
        if (next.has(first.id)) next.delete(first.id)
        else next.add(first.id)
        return next
      })
    }
    return (
      <div ref={first.id === initialExpandedRoot ? focusedThreadRef : undefined} data-slot="comment-thread" data-root-id={first.id} className="grid min-w-0 gap-1">
        {renderComment(first)}
        <div className="ml-12 grid min-w-0 gap-2">
          {replies.length > 0 && <button type="button" aria-expanded={expanded} onClick={toggle}
            className="w-fit! border-0! bg-transparent! p-0! text-ui-label! font-medium! text-muted-foreground! hover:underline">
            <span className="inline-flex items-center gap-2">
              <ChevronDown size={16} className={expanded ? 'rotate-180' : undefined} aria-hidden="true" />
              {showComments ? (expanded ? `Ẩn ${replies.length} phản hồi` : `Xem ${replies.length} phản hồi`) : trUi(expanded ? 'feed.hideReplies' : 'feed.viewReplies', { count: replies.length })}
            </span>
          </button>}
          {expanded && replies.length > 0 && <ul data-slot="comment-replies" className="m-0 grid min-w-0 list-none gap-2 p-0">
            {replies.map(comment => <li key={comment.id}>{renderComment(comment)}</li>)}
          </ul>}
          {pendingRoot === first.id && renderPendingComment()}
          {activeRoot === first.id && composer}
        </div>
      </div>
    )
  }

  return (
    <section className="feed-discussion flex min-w-0 flex-col gap-2 m-0! p-0!" aria-label={trUi("feed.comment")}>
      {inlineComposer && preview && (
        <div className="mb-3 grid gap-2" data-slot="friend-comment-preview">
          {roots.length > visibleRoots.length && onOpenPost && <button type="button" onClick={() => onOpenPost?.()} className="w-fit! border-0! bg-transparent! p-0! text-ui-label! font-semibold! text-muted-foreground! hover:underline">{trUi('feed.seeMoreComments')}</button>}
          {renderThread(preview)}
        </div>
      )}
      {showComments && <ul className="feed-comment-threads m-0 grid min-w-0 list-none gap-3 px-4 py-3">
        {visibleRoots.map(comment => <li key={comment.id}>{renderThread(comment)}</li>)}
      </ul>}
      {hasMore && <div ref={loadMoreRef} className="flex justify-center px-4 py-3" data-slot="comment-load-more">
        <button type="button" className="border-0! bg-transparent! text-ui-label! font-semibold! text-muted-foreground! hover:underline" onClick={() => setVisibleLimit(current => Math.min(Math.max(current, effectiveLimit) + 10, roots.length))}>{trUi('feed.seeMoreComments')}</button>
      </div>}
      {inlineComposer && newOwnRoots.length > 0 && <ul data-slot="own-comment-preview" className="m-0 mb-2 grid min-w-0 list-none gap-2 p-0">
        {newOwnRoots.map(comment => <li key={comment.id}>{renderThread(comment)}</li>)}
      </ul>}
      {pendingComment && (!pendingRoot || !visibleRoots.some(comment => comment.id === pendingRoot)) && renderPendingComment()}
      {commentActionError && <p role="alert" className="feed-comment-error mt-2 text-sm text-danger">{commentActionError}</p>}
      {!visibleReplyTarget && (composerTarget ? createPortal(composer, composerTarget) : composer)}
      {visibleReplyTarget && composerTarget && createPortal(
        <div className="flex items-center gap-2 px-4 py-3" data-slot="fixed-comment-return">
          <UserAvatar username={currentUser} name={ownName} className="size-9! shrink-0" />
          <button type="button" disabled={sending} onClick={() => updateEditor({ drafts, replyTo: null })}
            className="min-h-11! flex-1 rounded-2xl! border-0! bg-muted! px-3! text-left text-ui-body! text-muted-foreground!">
            {trUi('feed.commentAs', { name: ownName })}
          </button>
        </div>, composerTarget)}
    </section>
  )
}