import DetailCommentPage from './DetailCommentPage'
import { CommentDetailControls, type ThreadItemVariant } from './commentDetailControls'
import type { FeedComment } from '../commentTypes'
import { useUiTranslation, useUiLocale, formatUiRelativeTime, formatUiDate, formatUiNumber, resolveUiCopyLocale } from '@/shared/i18n/locale'
import { userLabel } from '../../../shared/utils/userLabel'
import { cn } from '../../../shared/lib/utils'
import { memo, useCallback, useContext, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react'
import { ModalPortalContext } from '../../../shared/ui/modalPortalContext'
import { CommentComposerTarget } from './commentComposerTarget'
import { SessionContext } from '../../../shared/context/SessionContext'
import { createPortal, flushSync } from 'react-dom'
import { ChevronDown, Ellipsis, SendHorizontal, Heart, MessageCircle, Smile, Sticker, X, Image as ImageIcon } from 'lucide-react'
import { DropdownMenu, DropdownMenuTrigger, DropdownMenuContent } from '../../../shared/ui/dropdown-menu'
import EmojiPicker from '../../../shared/ui/EmojiPicker'
import StickerPicker from '../../../shared/ui/StickerPicker'
import MediaViewer from '../../../shared/ui/MediaViewer'
import MediaAttachmentsView from '../../../shared/ui/MediaAttachmentsView'
import { Dialog, DialogContent, DialogDescription, DialogTitle } from '../../../shared/ui/dialog'
import type { MediaAttachment } from '../../../shared/utils/media'
import { formatPostActionCount } from './postCompactActions'
import UserAvatar from '../../../shared/ui/UserAvatar'
import { useLatest } from '../../../shared/hooks/useLatest'
import { useScopedState } from '../../../shared/hooks/useScopedState'
import { ApiContext } from '../../../shared/context/ApiContext'
import { useCommentPages } from '../hooks/useCommentPages'

import type { CommentSortOrder } from '../types'
import { applyCommentPreview } from '../utils/commentPreview'
export type { FeedComment } from '../types'

type CommentImage = MediaAttachment & { url: string }

type TranslationProps = { api: string; token: string; target: string }
export type DiscussionDraft = { replyTo: FeedComment | null; drafts: Record<number, string>; media?: Record<number, MediaAttachment[]>; sending?: boolean; error?: string }
const translationCache = new Map<string, string>()
const MAX_COMMENT_IMAGES = 12

export function FeedText({ text, api, token, target, maxLines, onExpand, mention, manualTranslation, inlineTranslation = false }: TranslationProps & {
  text: string
  manualTranslation?: boolean
  inlineTranslation?: boolean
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
  const wanted = (manualTranslation === undefined ? visible : (manualTranslation && visible)) && Boolean(bodyText.trim()) && Boolean(target)
  const cached = useMemo(() => wanted ? translationCache.get(key) : undefined, [wanted, key])
  const translated = fetched || cached || ''

  useEffect(() => {
    if (!target || !bodyText.trim()) return
    const observer = new IntersectionObserver(([entry]) => {
      if (entry.isIntersecting) {
        setVisible(true)
        observer.disconnect()
      }
    })
    if (host.current) observer.observe(host.current)
    return () => observer.disconnect()
  }, [target, bodyText])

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

  const visibleText = translated && wanted && !original ? translated : bodyText
  const isLong = Boolean(maxLines && (
    visibleText.length > maxLines * 70 ||
    visibleText.split('\n').length > maxLines
  ))
  const clamped = Boolean(maxLines && !expanded && (!inlineTranslation || isLong))
  const inlineToggle = inlineTranslation && translated && translated !== bodyText ? <button type="button" aria-pressed={!original} className="comment-inline-translation ml-2 inline h-auto min-h-0 w-auto border-0 bg-transparent p-0 align-baseline text-muted-foreground hover:underline" onClick={() => setOriginal(!original)}><span className="text-ui-body leading-[1.5] font-medium">{trUi(original ? 'feed.translateComment' : 'common.ui.originalContent')}</span></button> : null

  return (
    <div ref={host} className="feed-text">
      <p className={clamped ? 'feed-text-clamped m-0 overflow-hidden whitespace-pre-wrap wrap-anywhere leading-relaxed [display:-webkit-box] [-webkit-box-orient:vertical]' : 'm-0 whitespace-pre-wrap wrap-anywhere leading-relaxed'} style={clamped ? { WebkitLineClamp: maxLines } : undefined}>
        {hasMention && mention && <><button type="button" className="comment-mention inline border-0 bg-transparent p-0 text-primary hover:underline" onClick={mention.onOpen}><span className="font-medium">{mention.label}</span></button>{' '}</>}{visibleText}{!clamped && inlineToggle}
      </p>
      {isLong && clamped && (
        <button
          type="button"
          className="feed-text-more border-0 bg-transparent px-0 py-0.5 text-primary"
          onClick={() => onExpand ? onExpand() : setExpanded(true)}
        ><span className="text-ui-label font-bold">{trUi("common.seeMore")}</span></button>
      )}
      {clamped && inlineToggle}
      {!inlineTranslation && manualTranslation === undefined && translated && translated !== bodyText && (
        <button type="button" className="feed-text-toggle block min-h-11 w-fit border-0 bg-transparent p-0 text-primary hover:underline" onClick={() => setOriginal(!original)}>
          <span className="text-ui-caption font-semibold">{original ? trUi("calls.showTranslation") : trUi("common.ui.originalContent")}</span>
        </button>
      )}
      {wanted && failed && <small className="feed-translation-error text-ui-caption text-danger">Chưa dịch được. Đang hiển thị bản gốc.</small>}
    </div>
  )
}

const commentOptionClass = 'rounded-[--spacing(2.25)] border-0 bg-transparent px-3 py-2.5 text-left hover:bg-secondary'
const commentEditClass = 'feed-comment-edit mt-2 flex flex-col gap-2'
const commentEditButtonClass = 'rounded-[--spacing(2.25)] border-0 bg-secondary px-3 py-1.75 text-primary'
const fallbackAvatarClass = 'feed-comment-avatar grid h-7 flex-none basis-7 place-items-center rounded-full bg-secondary text-[0.6875rem] font-bold text-foreground'
const commentActionClass = 'inline-flex min-h-7 items-center justify-center gap-1 border-0 bg-transparent p-0 text-muted-foreground [&>svg]:shrink-0 [&>svg]:stroke-[1.75]'

/** Each heart owns its transient state; sibling actions never become disabled. */
const CommentHeart = memo(function CommentHeart({ id, liked, likes, showCount, onLike, onError }: {
  id: number; liked: boolean; likes?: number; showCount: boolean
  onLike: (id: number, liked: boolean) => Promise<void>; onError: (message: string) => void
}) {
  const trUi = useUiTranslation()
  const locale = useUiLocale()
  const [optimistic, setOptimistic] = useState<boolean | null>(null)
  const inFlight = useRef(false)
  const active = optimistic ?? liked
  const count = Math.max(0, (likes ?? Number(liked)) + Number(active) - Number(liked))
  async function toggle() {
    if (inFlight.current) return
    inFlight.current = true
    setOptimistic(!active)
    try { await onLike(id, !active) }
    catch (error) { onError(error instanceof Error ? error.message : 'Không thể thực hiện thao tác.') }
    finally { inFlight.current = false; setOptimistic(null) }
  }
  return <button type="button" className={cn(commentActionClass, "comment-heart aria-pressed:text-(--comment-heart-ink,rgb(239_68_68))")}
    aria-label={trUi(active ? "feed.liked" : "feed.like")} aria-pressed={active} aria-busy={optimistic !== null}
    onClick={() => void toggle()}>
    <Heart size={20} className="size-5 shrink-0" fill={active ? 'currentColor' : 'none'} aria-hidden="true" />
    {showCount && count > 0 && <span className="comment-count text-ui-body tabular-nums">{formatPostActionCount(count, locale)}</span>}
  </button>
}, (a, b) => a.id === b.id && a.liked === b.liked && a.likes === b.likes && a.showCount === b.showCount && a.onLike === b.onLike && a.onError === b.onError)

export function FeedDiscussion({ comments: sourceComments, postId, commentCount, pending, submit, uploadCommentMedia, editor, updateEditor, currentUser, postAuthor, postAuthorDisplayName, postContent, onEdit, onDelete, onReport, onLike, onAuthorOpen, variant = 'default', sortOrder = 'oldest', showComments = true, friendUsernames, onOpenPost, initialExpandedRoot, detailCommentId, onOpenComment, ...translation }: TranslationProps & {
  comments: FeedComment[]
  postId?: number
  commentCount?: number
  pending?: FeedComment
  submit: (content: string, parentId?: number, attachments?: MediaAttachment[]) => Promise<void | FeedComment[]>
  uploadCommentMedia?: (file: File) => Promise<MediaAttachment[]>
  editor: DiscussionDraft
  updateEditor: (value: DiscussionDraft) => void
  currentUser: string
  postAuthor?: string
  postAuthorDisplayName?: string
  postContent?: string
  onEdit: (id: number, content: string) => Promise<void | FeedComment[]>
  onDelete: (id: number) => Promise<void | FeedComment[]>
  onReport: (id: number, reason: string) => Promise<void>
  onLike?: (id: number, liked: boolean) => Promise<void | FeedComment[]>
  onAuthorOpen: (username: string) => void
  variant?: 'default' | 'post-page'
  sortOrder?: CommentSortOrder
  showComments?: boolean
  friendUsernames?: ReadonlySet<string>
  onOpenPost?: (rootId?: number) => void
  initialExpandedRoot?: number
  detailCommentId?: number
  onOpenComment?: (comment: FeedComment) => void
}) {
  const trUi = useUiTranslation()
  const locale = useUiLocale()

  const session = useContext(SessionContext)?.session
  const composerTarget = useContext(CommentComposerTarget)
  const detailControls = useContext(CommentDetailControls)
  const modalContainer = useContext(ModalPortalContext)
  const threadLayout = Boolean(composerTarget && showComments)
  const apiContext = useContext(ApiContext)
  const serverPages = useCommentPages(threadLayout && detailCommentId === undefined ? apiContext?.apiFetch : undefined, postId, session?.sessionId, sortOrder, initialExpandedRoot)
  const commentScope = JSON.stringify([session?.sessionId, postId, detailCommentId])
  const [pendingDelete, setPendingDelete] = useScopedState<number | null>(commentScope, null)
  const [pendingEdit, setPendingEdit] = useScopedState<{ id: number; content: string } | null>(commentScope, null)
  const confirmedComments = serverPages.enabled ? serverPages.comments : sourceComments
  const comments = applyCommentPreview(confirmedComments, pendingEdit, pendingDelete)
  const reconcileRef = useLatest(serverPages.reconcile)
  const { drafts, media = {} } = editor
  const detailComment = detailCommentId === undefined ? undefined : comments.find(item => item.id === detailCommentId)
  const replyTo = detailCommentId === undefined ? editor.replyTo : detailComment ?? null
  const [manualTranslations, setManualTranslations] = useState<Record<number, string>>({})
  const [visibleLimit, setVisibleLimit] = useState(10)
  const loadMoreRef = useRef<HTMLDivElement>(null)
  const [expandedThreads, setExpandedThreads] = useState<Set<number>>(() => new Set(initialExpandedRoot === undefined ? [] : [initialExpandedRoot]))
  const [collapsedThreads, setCollapsedThreads] = useState<Set<number>>(new Set())
  const [initialCommentIds] = useState(() => new Set(comments.map(comment => comment.id)))
  const [editingComment, setEditingComment] = useScopedState<number | null>(commentScope, null)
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
  const [editingText, setEditingText] = useScopedState(commentScope, '')
  const [reportingComment, setReportingComment] = useState<number | null>(null)
  const [reportReason, setReportReason] = useState('Nội dung spam')
  const [commentActionBusy, setCommentActionBusy] = useScopedState(commentScope, false)
  const [commentActionError, setCommentActionError] = useScopedState(commentScope, '')
  const likeRef = useLatest(onLike)
  const stableLike = useCallback(async (id: number, liked: boolean) => { const reconcile = reconcileRef.current; const updated = await likeRef.current?.(id, liked); reconcile(updated) }, [likeRef, reconcileRef])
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
  const modalCancel = useRef<HTMLButtonElement>(null)
  const mediaButton = useRef<HTMLButtonElement>(null)
  const [emojiOpen, setEmojiOpen] = useState(false)
  const [stickerOpen, setStickerOpen] = useState(false)
  const [replyComposerOpen, setReplyComposerOpen] = useState(false)
  const [discardOpen, setDiscardOpen] = useState(false)
  const replyComposerDraft = useRef<{ key: number; text: string; attachments: MediaAttachment[]; mediaError: string; error?: string } | null>(null)
  const [uploading, setUploading] = useState(false)
  const [mediaError, setMediaError] = useState("")
  const fileInput = useRef<HTMLInputElement>(null)
  const uploadLock = useRef<symbol | null>(null)
  const active = useRef(false)
  const latestEditor = useLatest(editor)
  const latestUpdate = useLatest(updateEditor)
  const [viewedMedia, setViewedMedia] = useState<{ items: CommentImage[]; activeIndex: number; modal?: boolean } | null>(null)
  useEffect(() => { active.current = true; return () => { active.current = false } }, [])
  const draftKey = replyTo?.id ?? 0
  useLayoutEffect(() => {
    if (draftKey && input.current) {
      input.current.focus()
      input.current.setSelectionRange(input.current.value.length, input.current.value.length)
    }
  }, [draftKey])
  const rawDraft = drafts[draftKey] || ''
  const draft = rawDraft
  const attachments = media[draftKey] ?? []
  const canSend = !uploading && Boolean(draft.trim() || attachments.length)
  function openReplyComposer() {
    if (busy.current || sending || uploadLock.current || replyComposerDraft.current) return
    replyComposerDraft.current = { key: draftKey, text: draft, attachments, mediaError, error: editor.error }
    flushSync(() => setReplyComposerOpen(true))
    fileInput.current?.click()
  }

  function discardReplyComposer() {
    const previous = replyComposerDraft.current
    if (!previous || busy.current || sending) return
    const current = latestEditor.current
    replyComposerDraft.current = null
    uploadLock.current = null
    setUploading(false)
    setMediaError(previous.mediaError)
    latestUpdate.current({
      ...current,
      error: previous.error,
      drafts: { ...current.drafts, [previous.key]: previous.text },
      media: { ...current.media, [previous.key]: previous.attachments },
    })
    setDiscardOpen(false)
    setReplyComposerOpen(false)
  }

  async function attachFiles(files: File[]) {
    if (!uploadCommentMedia || uploadLock.current || busy.current || sending || files.length === 0) return
    setMediaError('')
    const existing = latestEditor.current.media?.[draftKey] ?? []
    if (files.length + existing.length > MAX_COMMENT_IMAGES || files.some(file => !file.type.startsWith('image/') || !file.size || file.size > 20 * 1024 * 1024)) {
      setMediaError(trUi('feed.commentMediaInvalid', { count: formatUiNumber(MAX_COMMENT_IMAGES, locale) }))
      return
    }
    const upload = Symbol()
    uploadLock.current = upload
    setUploading(true)
    try {
      let nextAttachments = existing
      for (const file of files) {
        const uploaded = await uploadCommentMedia(file)
        if (!active.current || uploadLock.current !== upload) return
        if (uploaded.length !== 1 || uploaded[0].kind !== 'image') throw new Error(trUi('feed.commentMediaFailed'))
        const current = latestEditor.current
        nextAttachments = [...nextAttachments, ...uploaded]
        latestUpdate.current({ ...current, media: { ...current.media, [draftKey]: nextAttachments } })
      }
    } catch {
      if (active.current && uploadLock.current === upload) setMediaError(trUi('feed.commentMediaFailed'))
    } finally {
      if (uploadLock.current === upload) {
        uploadLock.current = null
        if (active.current) setUploading(false)
      }
    }
  }
  function removeAttachment(index: number) {
    if (busy.current || sending || uploadLock.current) return
    updateEditor({ ...editor, media: { ...media, [draftKey]: attachments.filter((_, i) => i !== index) } })
    setMediaError('')
  }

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
    if (sortOrder === 'engagement') {
      const score = (entries: FeedComment[]) => (entries[0]?.likes ?? 0) + (entries[0]?.threadReplyCount ?? entries.length - 1)
      const difference = score(bComments) - score(aComments)
      if (difference) return difference
    }
    const dateDiff = Date.parse(aComments[0]?.createdAt || '') - Date.parse(bComments[0]?.createdAt || '')
    return (sortOrder === 'oldest' ? 1 : -1) * (Number.isFinite(dateDiff) && dateDiff !== 0 ? dateDiff : a - b)
  })

  function reply(comment: FeedComment) {
    if (onOpenComment && comment.id > 0) {
      if (comment.id === detailCommentId) input.current?.focus()
      else onOpenComment(comment)
      return
    }
    updateEditor({ ...editor, drafts, replyTo: comment })
    const root = rootByID.get(comment.id)
    if (root) {
      setExpandedThreads(current => new Set([...current, root]))
      setCollapsedThreads(current => { const next = new Set(current); next.delete(root); return next })
    }
    if (replyTo?.id === comment.id) input.current?.focus()
  }

  async function send() {
    if (!canSend || uploadLock.current || busy.current || sending) return
    busy.current = true
    updateEditor({ ...editor, sending: true, error: '' })
    try {
      const content = draft.trim()
      const updated = attachments.length ? await submit(content, replyTo?.id, attachments) : await submit(content, replyTo?.id)
      serverPages.reconcile(updated, { author: currentUser, content, parentId: replyTo?.id, root: replyTo ? rootByID.get(replyTo.id) : undefined })
      updateEditor({ drafts: { ...drafts, [draftKey]: '' }, media: { ...media, [draftKey]: [] }, replyTo: null })
      replyComposerDraft.current = null
      setMediaError('')
      setReplyComposerOpen(false)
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
    return <><span aria-hidden="true" className="text-muted-foreground">·</span><time className="comment-time inline-flex items-center self-start text-ui-caption leading-5 font-normal text-muted-foreground" dateTime={comment.createdAt}
      title={formatUiDate(comment.createdAt, locale, { dateStyle: 'medium', timeStyle: 'short' })}>{commentTime(comment.createdAt)}</time></>
  }

  function openCommentMedia(items: MediaAttachment[], index: number, modal = false) {
    const selected = items[index]
    const images = items.filter((item): item is CommentImage => item.kind === 'image' && Boolean(item.url))
    const activeIndex = images.findIndex(item => item === selected)
    if (activeIndex >= 0) setViewedMedia({ items: images, activeIndex, modal })
  }

  const commentMediaViewer = viewedMedia && <MediaViewer {...viewedMedia} variant="fullscreen"
    onChange={activeIndex => setViewedMedia(current => current && { ...current, activeIndex })}
    onClose={() => setViewedMedia(null)} />

  function renderCommentMedia(items?: MediaAttachment[]) {
    const images = items?.filter((item): item is CommentImage => item.kind === 'image' && Boolean(item.url))
    if (!images?.length) return null
    if (images.length === 1) {
      const [image] = images
      return <button type="button" className="comment-media-preview mt-2 block max-w-full overflow-hidden rounded-xl border-0 bg-transparent p-0 shadow-none"
        aria-label={trUi('common.ui.viewPhotoNamed', { v1: image.name })} onClick={() => openCommentMedia(images, 0)}>
        <img src={image.url} alt={image.name} loading="lazy" decoding="async" className={image.name === 'sticker.png' ? 'max-h-32 max-w-full object-contain' : 'max-h-64 max-w-full object-contain'} />
      </button>
    }
    return <div className="mt-2 min-w-0 max-w-full" data-slot="comment-media-carousel">
      <MediaAttachmentsView items={images} layout="carousel" retainImageSource onImageClick={index => openCommentMedia(images, index)} />
    </div>
  }

  function renderComment(comment: FeedComment, itemVariant: ThreadItemVariant = "reply") {
    const focused = itemVariant === "focused"
    const ancestor = itemVariant === "ancestor"
    const parent = comment.parentId ? byID.get(comment.parentId) : undefined
    const authorName = userLabel(comment.authorDisplayName, comment.author)
    const translationKey = JSON.stringify([comment.content, translation.target])
    const wantsTranslation = manualTranslations[comment.id] !== translationKey
    const replyCount = comment.replyCount ?? comments.filter(item => item.parentId === comment.id).length
    return (
      <div className={focused ? "feed-comment-row comment-row-focused group/comment grid min-w-0 grid-cols-[auto_1fr] items-center gap-x-3 gap-y-2" : "feed-comment-row group/comment flex min-w-0 items-start gap-3"} data-comment-id={comment.id} data-thread-variant={itemVariant}>
        {variant === 'post-page'
          ? <UserAvatar username={comment.author} name={authorName} className={cn("feed-comment-avatar flex-none rounded-full text-[0.6875rem] font-bold", comment.parentId && !focused && !ancestor ? "comment-avatar-reply size-8" : "comment-avatar-root size-10")} />
          : <span className={fallbackAvatarClass} aria-hidden="true">{authorName.slice(0, 2).toUpperCase()}</span>}
        <div className={focused ? "feed-comment-body contents" : "feed-comment-body min-w-0 flex-1"}>
          <div className={focused ? "contents" : "feed-comment-bubble comment-bubble-flat comment-bubble-full w-full min-w-0 max-w-full wrap-anywhere text-ui-body text-foreground"}>
            <div className="comment-identity-line flex min-w-0 flex-wrap items-baseline gap-x-1.5 gap-y-0 text-sm leading-5 [&>span]:leading-5">
            <strong className={cn("m-0 inline-flex items-baseline self-start p-0 leading-5 font-semibold", focused ? "text-ui-body" : "text-ui-label")}>
              {comment.author ? (
                <button type="button" className="visitor-name-link m-0 inline h-auto min-h-0" onClick={() => onAuthorOpen(comment.author)}><span className="text-ui-body leading-5 font-semibold">{authorName}</span></button>
              ) : authorName}
            </strong>
            {renderCommentTime(comment)}
            {threadLayout && postAuthor && comment.author === postAuthor && <span className="text-xs font-normal text-muted-foreground">· {trUi('feed.threadAuthor')}</span>}
            <div className={`feed-comment-menu relative z-4 ml-auto inline-flex h-5 shrink-0 items-center self-start ${commentOptionsId === comment.id ? "opacity-100" : "opacity-100 [@media(hover:hover)_and_(pointer:fine)]:opacity-0 [@media(hover:hover)_and_(pointer:fine)]:group-hover/comment:opacity-100 group-focus-within/comment:opacity-100"} transition-opacity motion-reduce:transition-none`}>
              <button type="button" className="inline-flex size-5 min-h-0 min-w-0 items-center justify-center rounded-full border-0 bg-transparent p-0 text-muted-foreground hover:bg-muted focus-visible:outline-2 focus-visible:outline-ring" aria-label={trUi("common.ui.commentOptions")} aria-expanded={commentOptionsId === comment.id}
                onClick={event => { optionsTrigger.current = event.currentTarget; setCommentOptionsId(current => current === comment.id ? null : comment.id) }}>
                <Ellipsis size={16} />
              </button>
              {commentOptionsId === comment.id && createPortal(
                <div ref={optionsPanel} style={optionsPosition} className="feed-comment-options fixed z-feed-overlay box-border grid max-h-[calc(100dvh-16px)] min-w-[min(188px,calc(100vw-16px))] max-w-[calc(100vw-16px)] overflow-y-auto rounded-[--spacing(3.25)] border border-solid border-border-subtle bg-card p-1.25 shadow-[0_12px_38px_rgba(27,40,83,0.2)]" role="group" aria-label={trUi("common.ui.commentActions")}>
                  {comment.author === currentUser ? (
                    <>
                      <button type="button" className={cn(commentOptionClass, 'text-foreground')} disabled={commentActionBusy} onClick={() => {
                        setEditingComment(comment.id); setEditingText(comment.content); setReportingComment(null); setCommentOptionsId(null)
                      }}><span className="block text-[length:var(--text-xs)]">{trUi("feed.editComment")}</span></button>
                      <button type="button" className={cn('danger', commentOptionClass, 'text-danger')} disabled={commentActionBusy} onClick={() => {
                        setCommentOptionsId(null)
                        if (window.confirm('Xóa bình luận và các phản hồi bên dưới?')) void runAction(async () => {
                          setPendingDelete(comment.id)
                          try { serverPages.reconcile(await onDelete(comment.id)) }
                          finally { setPendingDelete(null) }
                        })
                      }}><span className="block text-[length:var(--text-xs)]">Xóa bình luận</span></button>
                    </>
                  ) : <button type="button" className={cn(commentOptionClass, 'text-foreground')} onClick={() => {
                    setReportingComment(comment.id); setEditingComment(null); setCommentOptionsId(null)
                  }}><span className="block text-[length:var(--text-xs)]">Báo cáo bình luận</span></button>}
                </div>, modalContainer ?? document.body
              )}
            </div>
            </div>
            <div className={focused ? "col-span-2 min-w-0 text-base leading-relaxed" : "contents"}>
            {!threadLayout && parent && !comment.content.startsWith(`@${parent.author} `) && <small className="feed-reply-to mt-1 block text-xs text-muted-foreground">{trUi("chat.reply") + ' '}{userLabel(parent.authorDisplayName, parent.author)}</small>}
            {editingComment === comment.id ? (
              <div className={commentEditClass}>
                <textarea className="box-border w-full rounded-[--spacing(2.75)] border border-solid border-border p-2.5" maxLength={1000} rows={3} value={editingText} onChange={event => setEditingText(event.target.value)} aria-label={trUi("feed.editComment")} />
                <div className="flex justify-end gap-2.5">
                  <button type="button" className={commentEditButtonClass} onClick={() => setEditingComment(null)}>{trUi("common.cancel")}</button>
                  <button type="button" className={commentEditButtonClass} disabled={commentActionBusy || (!editingText.trim() && !comment.attachments?.length)} onClick={() => void runAction(async () => {
                    const content = editingText.trim()
                    setPendingEdit({ id: comment.id, content })
                    setEditingComment(null)
                    try {
                      serverPages.reconcile(await onEdit(comment.id, content))
                    } catch (error) {
                      setEditingComment(comment.id)
                      setEditingText(content)
                      throw error
                    } finally { setPendingEdit(null) }
                  })}>{trUi("common.save")}</button>
                </div>
              </div>
            ) : comment.content ? <FeedText {...translation} manualTranslation={wantsTranslation} text={comment.content} maxLines={focused || ancestor ? undefined : 3} mention={parent?.author ? { username: parent.author, label: userLabel(parent.authorDisplayName, parent.author), onOpen: () => onAuthorOpen(parent.author) } : undefined} /> : null}
            {renderCommentMedia(comment.attachments)}
            </div>
          </div>
          <div className="feed-comment-actions col-span-2 mt-2 flex flex-wrap items-center gap-4 pl-0 text-ui-label text-muted-foreground">
            {variant === 'post-page' && onLike && comment.id > 0 && <>
              <CommentHeart id={comment.id} liked={Boolean(comment.liked)} likes={comment.likes} showCount={threadLayout} onLike={stableLike} onError={setCommentActionError} />
              {!threadLayout && <span aria-hidden="true">·</span>}
            </>}
            <button type="button" className={cn(commentActionClass, "hover:underline")} disabled={sending} onClick={() => reply(comment)} aria-label={trUi('common.ui.replyTo', { name: authorName })}>{threadLayout ? <><MessageCircle size={20} className="size-5 shrink-0 scale-95" aria-hidden="true" />{replyCount > 0 && <span className="comment-count text-ui-body tabular-nums">{formatPostActionCount(replyCount, locale)}</span>}</> : <span className="text-ui-caption">{trUi("chat.reply")}</span>}</button>
            {translation.target && comment.content.trim() && editingComment !== comment.id && <button type="button" className={cn(commentActionClass, "comment-translate-action hover:underline")} aria-pressed={wantsTranslation} onClick={() => setManualTranslations(current => ({ ...current, [comment.id]: wantsTranslation ? translationKey : "" }))}><span className="text-ui-body">{trUi(wantsTranslation ? "common.ui.originalContent" : "feed.translateComment")}</span></button>}
          </div>
          {reportingComment === comment.id && <div className={commentEditClass}>
            <select aria-label={trUi("common.ui.reportCommentReason")} value={reportReason} onChange={event => setReportReason(event.target.value)}>
              {['Nội dung spam','Quấy rối hoặc xúc phạm','Lừa đảo hoặc giả mạo','Nội dung không phù hợp'].map(reason => <option key={reason}>{reason}</option>)}
            </select>
            <div className="flex justify-end gap-2.5"><button type="button" className={commentEditButtonClass} onClick={() => setReportingComment(null)}>{trUi("common.cancel")}</button>
              <button type="button" className={commentEditButtonClass} disabled={commentActionBusy} onClick={() => void runAction(async () => {
                await onReport(comment.id, reportReason); setReportingComment(null)
              })}>{trUi("feed.sendReport")}</button></div>
          </div>}
        </div>
      </div>
    )
  }

  const inlineComposer = variant === 'post-page' && !showComments
  const roots = serverPages.enabled ? serverPages.roots.items : orderedThreads.map(([, entries]) => entries[0])
  if (showComments && composerTarget && !serverPages.enabled) roots.sort((a, b) => {
    const fresh = (comment: FeedComment) => comment.author === currentUser && !initialCommentIds.has(comment.id)
    const priority = Number(fresh(b)) - Number(fresh(a))
    return priority || (fresh(a) && fresh(b) ? Date.parse(b.createdAt) - Date.parse(a.createdAt) || b.id - a.id : 0)
  })
  const initialRoots = roots.filter(comment => initialCommentIds.has(comment.id))
  const newOwnRoots = inlineComposer ? roots.filter(comment => comment.author === currentUser && !initialCommentIds.has(comment.id)) : []
  const newest = (items: FeedComment[]) => [...items].sort((a, b) => Date.parse(b.createdAt) - Date.parse(a.createdAt) || b.id - a.id)[0]
  const preview = inlineComposer ? newest(initialRoots.filter(comment => friendUsernames?.has(comment.author)))
    ?? newest(initialRoots.filter(comment => comment.author === currentUser))
    ?? (friendUsernames ? newest(initialRoots) : undefined) : undefined
  const paged = showComments && Boolean(composerTarget)
  const focusedRootIndex = initialExpandedRoot === undefined ? -1 : roots.findIndex(comment => comment.id === initialExpandedRoot)
  const effectiveLimit = Math.max(visibleLimit, focusedRootIndex + 1)
  const visibleRoots = showComments ? (paged && !serverPages.enabled ? roots.slice(0, effectiveLimit) : roots) : [...(preview ? [preview] : []), ...newOwnRoots]
  const hasMore = serverPages.enabled ? serverPages.roots.hasMore : paged && effectiveLimit < roots.length
  const rootLoading = serverPages.enabled && serverPages.roots.status === 'loading'
  const rootError = serverPages.enabled && serverPages.roots.status === 'error'
  const loadMoreRoots = serverPages.loadMore
  useEffect(() => {
    const sentinel = loadMoreRef.current
    if (!hasMore || rootLoading || rootError || !sentinel || typeof IntersectionObserver === 'undefined') return
    const scrollRoot = sentinel.closest('[data-slot="post-detail-scroll"]')
    const observer = new IntersectionObserver(([entry]) => {
      if (entry.isIntersecting) {
        if (serverPages.enabled) loadMoreRoots()
        else setVisibleLimit(current => Math.min(Math.max(current, effectiveLimit) + 10, roots.length))
      }
    }, { root: scrollRoot, rootMargin: '0px 0px 240px 0px' })
    observer.observe(sentinel)
    return () => observer.disconnect()
  }, [hasMore, effectiveLimit, roots.length, rootLoading, rootError, serverPages.enabled, loadMoreRoots])
  // Fetch the first reply page for each displayed root, without expanding the
  // rest of its conversation. Root pagination still bounds this read-ahead.
  const replyPreviewRoots = visibleRoots.filter(root =>
    (root.threadReplyCount ?? root.replyCount ?? 0) > 0 &&
    serverPages.replies[root.id] === undefined
  ).map(root => root.id)
  const replyPreviewKey = replyPreviewRoots.join(',')
  useEffect(() => {
    if (!serverPages.enabled || !replyPreviewKey) return
    for (const id of replyPreviewKey.split(',').map(Number)) loadMoreRoots(id)
  }, [serverPages.enabled, replyPreviewKey, loadMoreRoots])
  const activeRoot = replyTo ? rootByID.get(replyTo.id) : undefined
  const pendingComment = pending && !comments.some(comment => comment.id > 0 && comment.author === pending.author && comment.content === pending.content && (comment.attachments?.[0]?.storageRef ?? "") === (pending.attachments?.[0]?.storageRef ?? "") && (comment.parentId ?? null) === (pending.parentId ?? null) && Date.parse(comment.createdAt) >= Date.parse(pending.createdAt)) ? pending : undefined
  const ownName = userLabel(session?.user.displayName || comments.find(comment => comment.author === currentUser && comment.authorDisplayName)?.authorDisplayName || (pending?.author === currentUser ? pending.authorDisplayName : undefined), currentUser)
  const postAuthorName = postAuthor ? userLabel(postAuthorDisplayName, postAuthor) : ''
  const commentPlaceholder = postAuthorName ? trUi('feed.commentTo', { name: postAuthorName }) : trUi('common.ui.writeCommentPlaceholder')
  const detailComposer = Boolean(composerTarget && (!replyTo || detailCommentId !== undefined))
  const compactComposer = variant === 'post-page'
  const compactInputClass = `comment-compact-input box-border block w-full min-w-0 flex-1 basis-0 min-h-8 max-h-32 resize-none border-0 bg-transparent px-0 py-1.5 text-foreground shadow-none ${draft ? 'field-sizing-content overflow-y-auto whitespace-pre-wrap break-words' : 'comment-input-empty h-8 overflow-hidden whitespace-nowrap text-ellipsis'}`
  const insertCommentEmoji = (emoji: string) => {
    const field = input.current
    const start = field?.selectionStart ?? draft.length
    const end = field?.selectionEnd ?? start
    const value = draft.slice(0, start) + emoji + draft.slice(end)
    if (value.length > 1000) return
    flushSync(() => updateEditor({ ...editor, drafts: { ...drafts, [draftKey]: value } }))
    input.current?.focus()
    input.current?.setSelectionRange(start + emoji.length, start + emoji.length)
  }
  const composerToolClass = 'comment-composer-tool static inline-grid size-8 min-h-0 min-w-0 shrink-0 place-items-center rounded-full border-0 bg-transparent p-0 text-muted-foreground shadow-none hover:text-foreground focus-visible:ring-2 focus-visible:ring-ring disabled:opacity-40'
  const quotedContent = replyTo ? replyTo.content : postContent
  const quotedName = replyTo ? userLabel(replyTo.authorDisplayName, replyTo.author) : postAuthorName
  const sendClass = 'comment-composer-send static size-9 min-h-9 min-w-9 rounded-ui-md border-0 bg-transparent text-primary shadow-none'
  const composerModal = <>
  <input type="file" multiple accept="image/jpeg,image/png,image/webp,image/gif,image/heic,image/heif" hidden ref={fileInput} data-slot="reply-composer-file-input"
    onChange={event => {
      const files = Array.from(event.target.files ?? [])
      event.target.value = ''
      if (replyComposerDraft.current) void attachFiles(files)
    }} />
  <Dialog open={replyComposerOpen} onOpenChange={open => { if (!open && !busy.current && !sending) setDiscardOpen(true) }}>
    <DialogContent portalContainer={modalContainer} showCloseButton={false} data-slot="feed-reply-composer-modal"
      aria-describedby={undefined}
      onOpenAutoFocus={event => { event.preventDefault(); modalCancel.current?.focus({ preventScroll: true }) }}
      onCloseAutoFocus={event => { event.preventDefault(); (mediaButton.current ?? input.current)?.focus({ preventScroll: true }) }}
      className="flex h-dvh max-h-dvh w-full max-w-none flex-col gap-0 overflow-hidden [&]:p-0 rounded-none border-0 transition-[translate] duration-300 ease-out starting:translate-y-[50dvh] motion-reduce:transition-none app-desktop:h-auto app-desktop:max-h-[85dvh] app-desktop:max-w-xl app-desktop:rounded-2xl app-desktop:border">
      <header className="grid shrink-0 grid-cols-[1fr_auto_1fr] items-center gap-2 px-4 pb-2 pt-[max(0.5rem,env(safe-area-inset-top))]">
        <button ref={modalCancel} type="button" className="min-h-11 justify-self-start rounded-lg border-0 bg-transparent px-2 text-sm text-foreground hover:bg-muted focus-visible:ring-2 focus-visible:ring-ring" disabled={sending} onClick={() => setDiscardOpen(true)}>{trUi('common.cancel')}</button>
        <DialogTitle className="col-start-2 text-base font-semibold">{trUi(replyTo ? 'feed.replyComposerTitle' : 'feed.comment')}</DialogTitle>
      </header>
      <div className="min-h-0 flex-1 overflow-y-auto overscroll-contain px-5 pb-4 pt-2 app-desktop:px-6">
        <div className="flex gap-3 pb-3">
          <div className="flex w-9 shrink-0 flex-col items-center gap-2 self-stretch">
            <UserAvatar username={replyTo?.author ?? postAuthor ?? currentUser} name={quotedName || ownName} className="comment-composer-avatar size-9 flex-none" />
            <span className="min-h-3 w-0.5 flex-1 rounded-full bg-border-subtle" aria-hidden="true" />
          </div>
          <div className="min-w-0 flex-1 pb-1 text-sm">
            <strong className="font-semibold">{quotedName}</strong>
            {quotedContent && <p className="m-0 mt-0.5 line-clamp-3 whitespace-pre-wrap break-words text-foreground">{quotedContent}</p>}
          </div>
        </div>
        <div className="flex gap-3">
          <div className="flex w-9 shrink-0 flex-col items-center gap-2 self-stretch">
            <UserAvatar username={currentUser} name={ownName} className="comment-composer-avatar size-9 flex-none" />
            <span className="w-0.5 flex-1 rounded-full bg-border-subtle" aria-hidden="true" />
          </div>
          <div className="min-w-0 flex-1">
            <strong className="block text-sm font-semibold">{ownName}</strong>
            <textarea data-slot="comment-input" rows={1} maxLength={1000} disabled={sending}
              aria-label={trUi('common.ui.writeComment')}
              placeholder={replyTo ? trUi('feed.replyToPerson', { name: quotedName }) : commentPlaceholder}
              className="comment-modal-input border-0 bg-transparent p-0 shadow-none outline-none mt-0.5 block max-h-32 min-h-7 w-full field-sizing-content resize-none text-base leading-6 text-foreground placeholder:text-muted-foreground"
              value={draft} onChange={event => updateEditor({ ...editor, replyTo, drafts: { ...drafts, [draftKey]: event.target.value } })} />
            {attachments.length > 0 && <div className="mt-2 min-w-0 [&_[data-slot=post-media-carousel]_img]:max-h-[min(52dvh,36rem)]" data-slot="reply-composer-attachments">
              <MediaAttachmentsView items={attachments} layout="carousel" onImageClick={index => openCommentMedia(attachments, index, true)} onRemove={uploading || sending ? undefined : removeAttachment} />
            </div>}
            <button type="button" disabled={!uploadCommentMedia || uploading || sending || attachments.length >= MAX_COMMENT_IMAGES}
              className="mt-1 inline-flex min-h-11 items-center gap-2 rounded-lg border-0 bg-transparent p-0 text-sm text-muted-foreground hover:text-foreground focus-visible:ring-2 focus-visible:ring-ring disabled:opacity-40"
              onClick={() => fileInput.current?.click()}>
              <ImageIcon size={21} aria-hidden="true" />{trUi('feed.commentAddPhotos')}
            </button>
            {uploading && <p role="status" className="mt-1 text-sm text-muted-foreground">{trUi('feed.commentMediaUploading')}</p>}
            {mediaError && <p role="alert" className="mt-1 break-words text-sm text-danger">{mediaError}</p>}
            {error && <p role="alert" className="mt-1 break-words text-sm text-danger">{error}</p>}
          </div>
        </div>
      </div>
      <footer className="flex shrink-0 items-center justify-between gap-3 border-t border-border-subtle bg-card px-5 pt-3 pb-[max(0.75rem,env(safe-area-inset-bottom))] app-desktop:px-6">
        <span className="text-xs tabular-nums text-muted-foreground">{attachments.length > 0 && `${formatUiNumber(attachments.length, locale)}/${formatUiNumber(MAX_COMMENT_IMAGES, locale)}`}</span>
        <button type="button" disabled={!canSend || sending} onClick={() => void send()}
          className="min-h-11 rounded-full border-0 bg-primary px-5 text-sm font-semibold text-primary-foreground focus-visible:ring-2 focus-visible:ring-ring disabled:opacity-40">
          {trUi('common.send')}
        </button>
      </footer>
    </DialogContent>
  </Dialog>
    <Dialog open={discardOpen} onOpenChange={setDiscardOpen}>
      <DialogContent portalContainer={modalContainer} showCloseButton={false} role="alertdialog" data-slot="feed-reply-composer-discard"
        onCloseAutoFocus={event => {
          event.preventDefault()
          if (replyComposerDraft.current) modalCancel.current?.focus()
        }}
        className="flex flex-col gap-3 [&]:p-5">
        <DialogTitle>{trUi('feed.commentDiscardTitle')}</DialogTitle>
        <DialogDescription>{trUi('feed.commentDiscardDescription')}</DialogDescription>
        <div className="flex flex-wrap justify-end gap-2">
          <button type="button" className="min-h-11 rounded-lg border-0 bg-muted px-3 text-sm text-foreground focus-visible:ring-2 focus-visible:ring-ring"
            onClick={() => setDiscardOpen(false)}>{trUi('feed.commentKeepEditing')}</button>
          <button type="button" className="min-h-11 rounded-lg border border-danger bg-transparent px-3 text-sm font-semibold text-danger focus-visible:ring-2 focus-visible:ring-ring"
            onClick={discardReplyComposer}>{trUi('feed.commentDiscardConfirm')}</button>
        </div>
      </DialogContent>
    </Dialog>
  </>
  const composer = (
      <form className={replyTo ? "feed-comment-form comment-form-reply m-0 mt-2 min-w-0 border-0 bg-transparent p-0 shadow-none" : detailComposer ? "feed-comment-form comment-form-detail m-0 border-0 bg-transparent p-0 shadow-none" : "feed-comment-form m-0 p-0"} data-slot={replyTo ? 'reply-composer' : 'comment-composer'} onSubmit={(event) => { event.preventDefault(); void send() }}>
         <div className={detailComposer || (threadLayout && replyTo) ? "feed-comment-compose comment-compose-pill flex min-w-0 items-center gap-2 rounded-3xl border border-border-subtle bg-muted p-1.5" : inlineComposer || replyTo ? "feed-comment-compose comment-compose-inline flex min-w-0 items-start gap-2" : "feed-comment-compose flex items-end gap-2"}>
          {variant === 'post-page' && <UserAvatar username={currentUser} name={ownName} className={replyTo ? "feed-comment-composer-avatar comment-composer-reply-avatar size-8 flex-none" : "feed-comment-composer-avatar size-9 flex-none"} />}
          <div className={detailComposer || (threadLayout && replyTo) ? "flex min-w-0 flex-1 flex-nowrap items-center gap-1 pr-1" : replyTo ? "comment-compose-reply-body border-0 shadow-none outline-none flex min-w-0 flex-1 flex-col rounded-2xl bg-muted px-3 py-2" : inlineComposer ? "flex min-w-0 flex-1 items-center rounded-full bg-muted px-3" : "contents"}>
          <div className="contents text-ui-body leading-5">
          <textarea data-slot="comment-input" ref={input} className={compactComposer ? compactInputClass : undefined} rows={variant === 'post-page' ? 1 : 2} maxLength={1000} disabled={sending}
            aria-label={replyTo ? trUi('common.ui.respondTo', { name: userLabel(replyTo.authorDisplayName, replyTo.author) }) : trUi("common.ui.writeComment")}
            placeholder={replyTo ? trUi('feed.replyToPerson', { name: userLabel(replyTo.authorDisplayName, replyTo.author) }) : commentPlaceholder}
            value={draft} onChange={(event) => updateEditor({ ...editor, replyTo, drafts: { ...drafts, [draftKey]: event.target.value } })}
            onKeyDown={(event) => {
              if (event.key === 'Enter' && !event.shiftKey && !event.nativeEvent.isComposing) {
                event.preventDefault()
                void send()
              }
            }} />
          </div>
          {variant === 'post-page' && <div className="flex shrink-0 items-center gap-0" data-slot="comment-composer-tools">
            <DropdownMenu modal={false} open={emojiOpen} onOpenChange={setEmojiOpen}>
              <DropdownMenuTrigger asChild><button type="button" className={composerToolClass} disabled={sending} aria-label={trUi("common.ui.addEmoji")}><Smile size={18} aria-hidden="true" /></button></DropdownMenuTrigger>
              <DropdownMenuContent container={modalContainer} align="end" side="top" className="w-72 max-w-[calc(100vw-24px)] p-0" onCloseAutoFocus={event => { event.preventDefault(); input.current?.focus() }}>
                <EmojiPicker onSelect={emoji => { setEmojiOpen(false); insertCommentEmoji(emoji) }} />
              </DropdownMenuContent>
            </DropdownMenu>
            <DropdownMenu modal={false} open={stickerOpen} onOpenChange={setStickerOpen}>
              <DropdownMenuTrigger asChild><button type="button" disabled={!uploadCommentMedia || sending || uploading} className={composerToolClass} aria-label={trUi("chat.selectSticker")}><Sticker size={18} aria-hidden="true" /></button></DropdownMenuTrigger>
              <DropdownMenuContent container={modalContainer} align="end" side="top" className="w-72 max-w-[calc(100vw-24px)] p-0">
                <StickerPicker disabled={sending || uploading} userId={session?.user.id} onSelect={file => { setStickerOpen(false); void attachFiles([file]) }} />
              </DropdownMenuContent>
            </DropdownMenu>
            <button ref={mediaButton} type="button" disabled={!uploadCommentMedia || sending || uploading} className={composerToolClass} aria-label={trUi("common.ui.attachMedia")} onClick={openReplyComposer}><ImageIcon size={18} aria-hidden="true" /></button>
          </div>}
          {replyTo && <div className="flex shrink-0 items-center justify-end gap-2">{!threadLayout && <button type="button" className="comment-composer-cancel static h-auto min-h-0 w-auto min-w-0 border-0 bg-transparent px-2 text-muted-foreground shadow-none" disabled={sending} onClick={() => updateEditor({ ...editor, drafts, replyTo: null })}><span className="text-ui-label">{trUi("common.cancel")}</span></button>}<button type="submit" className={cn(sendClass, "disabled:opacity-40")} disabled={sending || !canSend} aria-label={trUi("common.ui.sendComment")}><SendHorizontal size={20} aria-hidden="true" /></button></div>}
          {detailComposer && !replyTo && <div className="flex shrink-0 items-center justify-end"><button type="submit" className={cn(sendClass, "comment-composer-send-muted disabled:text-muted-foreground")} disabled={sending || !canSend} aria-label={trUi("common.ui.sendComment")}><SendHorizontal size={20} aria-hidden="true" /></button></div>}
          {!replyTo && !detailComposer && <button className={cn(sendClass, "comment-composer-send-muted comment-composer-send-inline grid shrink-0 place-items-center rounded-full p-0 disabled:text-muted-foreground")} type="submit" disabled={sending || !canSend} aria-label={trUi("common.ui.sendComment")}>
            {variant === 'post-page' ? <SendHorizontal size={21} aria-hidden="true" /> : trUi("common.send")}
          </button>}
          </div>
        </div>
        {attachments.length > 0 && !replyComposerOpen && <div className="mt-2 min-w-0 max-w-full">
          <MediaAttachmentsView items={attachments} layout="carousel" onImageClick={index => openCommentMedia(attachments, index)} onRemove={uploading || sending ? undefined : removeAttachment} />
        </div>}
        {uploading && <p role="status" className="mt-1 text-xs text-muted-foreground">{trUi("feed.commentMediaUploading")}</p>}
        {mediaError && <p role="alert" className="mt-1 text-xs text-danger">{mediaError}</p>}
        {error && <p role="alert" className="feed-comment-error mt-2 text-ui-caption text-danger">{error}</p>}
      </form>
  )

  function renderPendingComment() {
    if (!pendingComment) return null
    return (
      <div className="feed-comment-row outgoing-preview mb-2 flex min-w-0 items-start gap-3" data-slot="pending-comment" aria-busy="true">
        {variant === 'post-page'
          ? <UserAvatar username={pendingComment.author} name={userLabel(pendingComment.authorDisplayName, pendingComment.author)} className={cn("feed-comment-avatar flex-none rounded-full text-[0.6875rem] font-bold", pendingComment.parentId ? "comment-avatar-reply size-8" : "comment-avatar-root size-10")} />
          : <span className={fallbackAvatarClass} aria-hidden="true">{userLabel(pendingComment.authorDisplayName, pendingComment.author).slice(0, 2).toUpperCase()}</span>}
        <div className="feed-comment-body min-w-0 flex-1">
          <div className="feed-comment-bubble comment-bubble-flat w-fit min-w-0 max-w-full wrap-anywhere text-ui-body text-foreground">
            <strong className="text-ui-label">{userLabel(pendingComment.authorDisplayName, pendingComment.author)}</strong>
            <p className="pending-content">{(() => {
              const parent = pendingComment.parentId ? byID.get(pendingComment.parentId) : undefined
              const tag = parent?.author ? `@${parent.author} ` : ""
              return parent && tag && pendingComment.content.startsWith(tag) ? <><strong className="comment-pending-mention text-ui-label font-medium text-primary">{userLabel(parent.authorDisplayName, parent.author)}</strong>{" "}{pendingComment.content.slice(tag.length)}</> : pendingComment.content
            })()}</p>
            {renderCommentMedia(pendingComment.attachments)}
            <span role="status" className="text-ui-label text-muted-foreground">{trUi('feed.posting')}</span>
          </div>
        </div>
      </div>
    )
  }

  // Animate the actual layout height so following threads move with the replies.
  function animateReplyToggle(button: HTMLButtonElement, update: () => void) {
    const thread = button.closest<HTMLElement>('[data-slot="comment-thread"]')
    if (!thread || typeof thread.animate !== 'function' || window.matchMedia?.('(prefers-reduced-motion: reduce)').matches) {
      update()
      return
    }
    const from = thread.getBoundingClientRect().height
    thread.getAnimations().filter(animation => animation.id === 'comment-reply-height').forEach(animation => animation.cancel())
    flushSync(update)
    const to = thread.getBoundingClientRect().height
    if (Math.abs(from - to) < 1) return
    const animation = thread.animate(
      [{ height: `${from}px`, overflow: 'clip' }, { height: `${to}px`, overflow: 'clip' }],
      { duration: 260, easing: 'cubic-bezier(0.2, 0, 0, 1)' },
    )
    animation.id = 'comment-reply-height'
  }

  const focusedThreadRef = useRef<HTMLDivElement>(null)
  const focusedPresent = initialExpandedRoot !== undefined && roots.some(root => root.id === initialExpandedRoot)
  const focusedReplyCount = roots.find(root => root.id === initialExpandedRoot)?.threadReplyCount ?? 0
  const focusedReplyStatus = initialExpandedRoot === undefined ? undefined : serverPages.replies[initialExpandedRoot]?.status
  useEffect(() => {
    if (serverPages.enabled && initialExpandedRoot !== undefined && focusedReplyCount > 0 && focusedReplyStatus === undefined) loadMoreRoots(initialExpandedRoot)
  }, [serverPages.enabled, initialExpandedRoot, focusedReplyCount, focusedReplyStatus, loadMoreRoots])
  useEffect(() => {
    if (composerTarget && initialExpandedRoot !== undefined) focusedThreadRef.current?.scrollIntoView?.({ block: 'nearest' })
  }, [composerTarget, initialExpandedRoot, focusedPresent])

  const pendingRoot = pendingComment?.parentId ? rootByID.get(pendingComment.parentId) : undefined
  const visibleReplyTarget = activeRoot !== undefined && !collapsedThreads.has(activeRoot) && visibleRoots.some(comment => comment.id === activeRoot)

  function renderThread(first: FeedComment) {
    const replies = threads.get(first.id)?.slice(1) ?? []
    const expanded = !collapsedThreads.has(first.id) && (threadLayout || expandedThreads.has(first.id) || activeRoot === first.id || pendingRoot === first.id)
    const toggle = () => {
      if (inlineComposer && onOpenPost) { onOpenPost(first.id); return }
      if (threadLayout) {
        setCollapsedThreads(current => { const next = new Set(current); if (expanded) next.add(first.id); else next.delete(first.id); return next })
        return
      }
      if (activeRoot === first.id || pendingRoot === first.id) return
      setExpandedThreads(current => {
        const next = new Set(current)
        if (next.has(first.id)) next.delete(first.id)
        else next.add(first.id)
        return next
      })
    }
    if (threadLayout) {
      const showAll = expandedThreads.has(first.id) && !collapsedThreads.has(first.id)
      const items = showAll ? replies : replies.slice(0, 1)
      const hidden = replies.slice(items.length)
      const remoteReplyPage = serverPages.replies[first.id]
      const replyTotal = first.threadReplyCount ?? replies.length
      const remoteHasMore = serverPages.enabled && replyTotal > 0 && (remoteReplyPage?.hasMore ?? true)
      const replyLoading = remoteReplyPage?.status === 'loading'
      const replyError = remoteReplyPage?.status === 'error'
      const hasPending = pendingRoot === first.id
      const hasComposer = activeRoot === first.id
      const showBranches = items.length > 0 || hasPending || hasComposer || (remoteHasMore && !replyLoading)
      const branchClass = (last: boolean) => `relative min-w-0 ${last ? '' : 'pb-5'} before:pointer-events-none before:absolute before:-left-6 before:top-0 before:h-4 before:w-4 before:rounded-bl-2xl before:border-b-2 before:border-l-2 before:border-border-subtle before:content-[''] ${last ? '' : "after:pointer-events-none after:absolute after:-left-6 after:top-0 after:bottom-0 after:border-l-2 after:border-border-subtle after:content-['']"}`
      const toggleMore = () => {
        if (remoteHasMore && (showAll || replies.length === 0)) {
          serverPages.loadMore(first.id)
          setExpandedThreads(current => new Set([...current, first.id]))
          return
        }
        setExpandedThreads(current => { const next = new Set(current); if (showAll) next.delete(first.id); else next.add(first.id); return next })
        setCollapsedThreads(current => { const next = new Set(current); next.delete(first.id); return next })
      }
      return (
        <div ref={first.id === initialExpandedRoot ? focusedThreadRef : undefined} data-slot="comment-thread" data-root-id={first.id} className="grid min-w-0">
          <div className="relative min-w-0">
            {renderComment(first)}
            {showBranches && <span aria-hidden="true" data-slot="reply-connector" className="pointer-events-none absolute bottom-0 left-5 top-12 border-l-2 border-border-subtle" />}
          </div>
          {showBranches && <div className="relative ml-11 grid min-w-0 pt-3 before:pointer-events-none before:absolute before:-left-6 before:top-0 before:h-3 before:border-l-2 before:border-border-subtle before:content-['']">
            {items.length > 0 && <ul data-slot="comment-replies" className="m-0 grid min-w-0 list-none p-0">
              {items.map((comment, index) => <li key={comment.id} className={branchClass(index === items.length - 1 && !hasPending && !hasComposer)}>{renderComment(comment)}{hidden.length > 0 && index === items.length - 1 && !hasPending && !hasComposer && <span aria-hidden="true" className="pointer-events-none absolute bottom-0 left-4 top-10 border-l-2 border-border-subtle" />}</li>)}
            </ul>}
            {hasPending && <div className={branchClass(!hasComposer)}>{renderPendingComment()}</div>}
            {hasComposer && <div className={branchClass(true)}>{composer}</div>}
            {(replies.length > 1 || (remoteHasMore && !replyLoading)) && <div className="relative pt-2 text-ui-label">
              {hidden.length > 0 && <span aria-hidden="true" className="pointer-events-none absolute left-4 top-0 h-2 border-l-2 border-border-subtle" />}
              <button type="button" data-slot="reply-more" aria-expanded={showAll && replies.length > 0} disabled={replyLoading} onClick={event => animateReplyToggle(event.currentTarget, toggleMore)}
                className="comment-more-replies inline-flex min-h-7 w-fit items-center gap-2 rounded-full border-0 bg-transparent px-0 py-1 text-muted-foreground hover:underline">
                {hidden.length > 0 && <span className="relative inline-flex shrink-0 items-center pl-1" aria-hidden="true">
                  <UserAvatar username={hidden[0].author} name={userLabel(hidden[0].authorDisplayName, hidden[0].author)} className="comment-more-avatar size-5 shrink-0 rounded-full" />
                  <span className="-ml-1 grid size-5 place-items-center rounded-full bg-foreground text-background ring-1 ring-card"><ChevronDown size={12} /></span>
                </span>}
                {replyLoading ? trUi('common.loading') : replyError ? trUi('common.retry') : remoteHasMore ? trUi('feed.showMoreReplies') : showAll ? trUi('feed.hideReplies', { count: replies.length - 1 }) : trUi('feed.showMoreReplies')}
              </button>
            </div>}
          </div>}
        </div>
      )
    }
    return (
      <div ref={first.id === initialExpandedRoot ? focusedThreadRef : undefined} data-slot="comment-thread" data-root-id={first.id} className="grid min-w-0 gap-1">
        {renderComment(first)}
        <div className="ml-12 grid min-w-0 gap-2">
          {(replies.length > 0 || Boolean(first.threadReplyCount)) && <button type="button" aria-expanded={expanded} onClick={event => animateReplyToggle(event.currentTarget, toggle)}
            className="comment-toggle-replies w-fit border-0 bg-transparent p-0 text-muted-foreground hover:underline">
            <span className="inline-flex items-center gap-2 text-ui-label font-medium">
              <ChevronDown size={16} className={expanded ? 'rotate-180' : undefined} aria-hidden="true" />
              {showComments ? (expanded ? `Ẩn ${replies.length} phản hồi` : `Xem ${replies.length} phản hồi`) : trUi(expanded ? 'feed.hideReplies' : 'feed.viewReplies', { count: first.threadReplyCount ?? replies.length })}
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

  if (detailCommentId !== undefined) {
    return <DetailCommentPage key={detailCommentId} comments={comments} id={detailCommentId} sortOrder={sortOrder}
      renderComment={renderComment} controls={detailControls}
      composer={composerTarget ? createPortal(composer, composerTarget) : composer}
      pending={pendingComment ? renderPendingComment() : null} pendingParent={pendingComment?.parentId}
      extra={<>{composerModal}{commentActionError && <p role="alert" className="p-4 text-danger">{commentActionError}</p>}{commentMediaViewer}</>} />
  }

  return (
    <section className="feed-discussion m-0 p-0 flex min-w-0 flex-col gap-2" aria-label={trUi("feed.comment")}>
      {inlineComposer && preview && (
        <div className="mb-3 grid gap-2" data-slot="friend-comment-preview">
          {(commentCount ?? roots.length) > visibleRoots.length && onOpenPost && <button type="button" onClick={() => onOpenPost?.()} className="comment-more-roots w-fit border-0 bg-transparent p-0 text-muted-foreground hover:underline"><span className="text-ui-label font-semibold">{trUi('feed.seeMoreComments')}</span></button>}
          {renderThread(preview)}
        </div>
      )}
      {showComments && <ul className={`feed-comment-threads m-0 grid min-w-0 list-none [&>li]:mt-3 ${composerTarget ? "gap-0 divide-y divide-border-subtle p-0 [&>li]:px-4 [&>li]:py-4" : "gap-3 px-4 py-3"}`}>
        {composerTarget && pendingComment && !pendingRoot && <li key="pending-root">{renderPendingComment()}</li>}
        {visibleRoots.map(comment => <li key={comment.id}>{renderThread(comment)}</li>)}
      </ul>}
      {hasMore && <div ref={loadMoreRef} className="flex justify-center px-4 py-3" data-slot="comment-load-more">
        <button type="button" className="comment-more-roots comment-load-more w-auto border-0 bg-transparent text-muted-foreground hover:underline" disabled={rootLoading} onClick={() => serverPages.enabled ? loadMoreRoots() : setVisibleLimit(current => Math.min(Math.max(current, effectiveLimit) + 10, roots.length))}><span className="text-ui-label font-semibold">{rootLoading ? trUi('common.loading') : rootError ? trUi('common.retry') : trUi('feed.seeMoreComments')}</span></button>
      </div>}
      {inlineComposer && newOwnRoots.length > 0 && <ul data-slot="own-comment-preview" className="m-0 mb-2 grid min-w-0 list-none gap-2 p-0">
        {newOwnRoots.map(comment => <li key={comment.id}>{renderThread(comment)}</li>)}
      </ul>}
      {pendingComment && !(showComments && composerTarget && !pendingRoot) && (!pendingRoot || !visibleRoots.some(comment => comment.id === pendingRoot)) && renderPendingComment()}
      {commentActionError && <p role="alert" className="feed-comment-error mt-2 text-ui-caption text-danger">{commentActionError}</p>}
      {!visibleReplyTarget && (composerTarget ? createPortal(composer, composerTarget) : composer)}
      {visibleReplyTarget && composerTarget && createPortal(
        <div className="flex items-center gap-2 px-4 py-3" data-slot="fixed-comment-return">
          <UserAvatar username={currentUser} name={ownName} className="comment-composer-avatar size-9 flex-none" />
          <button type="button" disabled={sending} onClick={() => updateEditor({ ...editor, drafts, replyTo: null })}
            className="comment-return-control min-h-11 flex-1 rounded-ui-lg border-0 bg-muted px-3 text-left text-muted-foreground">
            <span className="text-ui-body">{commentPlaceholder}</span>
          </button>
        </div>, composerTarget)}
      {composerModal}
      {commentMediaViewer}
    </section>
  )
}