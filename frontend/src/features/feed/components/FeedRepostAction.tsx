import { useUiTranslation, useUiLocale, formatUiNumber } from '@/shared/i18n/locale'
import { useContext, useEffect, useId, useMemo, useRef, useState } from 'react'
import { Copy, Forward, MessageCircle, Quote, Repeat2, Send, Share } from 'lucide-react'
import { DropdownMenu, DropdownMenuTrigger, DropdownMenuContent, DropdownMenuItem } from '../../../shared/ui/dropdown-menu'
import { ModalPortalContext } from '../../../shared/ui/modalPortalContext'
import UserAvatar from '../../../shared/ui/UserAvatar'
import MediaAttachmentsView from '../../../shared/ui/MediaAttachmentsView'
import { parsePostExtras } from '../utils/postExtras'
import { Button } from '../../../shared/ui/button'
import type { ApiRequest } from '../../../shared/types/api'
import { publishRepost, undoRepost } from '../api/posts'
import { createSessionMutationEngine } from '../../../shared/lib/mutationEngine'
import { isUncertainPostMutationFailure, PostMutationHttpError, readAuthoritativePostAfterFailure } from '../utils/postMutationReconciliation'
import { postShareUrl } from '../utils/postSharing'
import type { Post } from '../types'
import { postActionClassName } from './postCardStyles'
import { compactPostActionClassName, formatPostActionCount, threadPostActionClassName } from './postCompactActions'

type Props = {
  post: Post
  compact?: boolean
  thread?: boolean
  mode?: 'combined' | 'repost' | 'share'
  request: ApiRequest
  onUpdated: (post: Post) => void
  onRemoved?: (id: number) => void
  onShareToChat?: (url: string) => void
  onChanged?: () => void
  onFeedback: (message: string, kind?: 'success' | 'error') => void
}

export default function FeedRepostAction({ post, request, onUpdated, onRemoved, onChanged, onFeedback, onShareToChat, compact = false, thread = false, mode = 'combined' }: Props) {
  const trUi = useUiTranslation()
  const locale = useUiLocale()

  const portalContainer = useContext(ModalPortalContext)
  const [menuOpen, setMenuOpen] = useState(false)
  const mounted = useRef(false)
  useEffect(() => { mounted.current = true; return () => { mounted.current = false } }, [])
  const [open, setOpen] = useState(false)
  const [busy, setBusy] = useState(false)
  const mutation = useRef(false)
  const repostMutations = useMemo(() => createSessionMutationEngine(), [])
  const [quote, setQuote] = useState(false)
  const [draft, setDraft] = useState('')
  const [error, setError] = useState('')
  const dialog = useRef<HTMLDialogElement>(null)
  const title = useId()

  useEffect(() => {
    if (!open || !dialog.current) return
    const element = dialog.current
    element.showModal()
    return () => element.close()
  }, [open])

  const canRepost = !post.originalPost && post.visibility !== 'private'
  const removedId = post.myRepostId
  const link = () => postShareUrl(post.repostKind === 'quick' ? post.originalPost?.id ?? post.id : post.id, window.location, post.repostKind === 'quick' ? post.originalPost?.author ?? post.author : post.author)
  const count = [...draft.trim()].length

  async function copyLink() {
    try {
      await navigator.clipboard.writeText(link())
      if (!mounted.current) return
      setOpen(false)
      onFeedback('Đã sao chép liên kết bài viết.', 'success')
    } catch {
      setError('Không thể sao chép liên kết bài viết.')
    }
  }

  function showFailure(message: string) {
    setError(message)
    if (!dialog.current?.isConnected) onFeedback(message, 'error')
  }

  /**
   * The repost may have committed before its reply was lost. A quick repost
   * and an undo can be checked with the post's own GET; a quote cannot, and
   * resending it could publish a duplicate, so the user is asked to check.
   */
  async function settleUncertain(kind: 'quick' | 'quote' | 'undo'): Promise<boolean> {
    if (kind === 'quote') {
      onChanged?.()
      showFailure(trUi('feed.quoteMaybePosted'))
      return true
    }
    const confirmed = await repostMutations.reconcile({
      method: kind === 'undo' ? 'DELETE' : 'POST',
      path: `/api/posts/${post.id}/repost`,
      isCurrent: () => mounted.current,
      read: () => readAuthoritativePostAfterFailure(request, post.id),
      commit: () => {},
    }).catch(() => null)
    if (!confirmed || !mounted.current) return false
    if (Boolean(confirmed.myRepostId) !== (kind !== 'undo')) {
      showFailure(trUi('feed.repostUnconfirmed'))
      return true
    }
    if (kind === 'undo' && removedId) onRemoved?.(removedId)
    onUpdated({ ...post, myRepostId: confirmed.myRepostId, repostCount: confirmed.repostCount })
    onChanged?.()
    setOpen(false)
    setDraft('')
    onFeedback(trUi('feed.repostVerified'), 'success')
    return true
  }

  async function submit(kind: 'quick' | 'quote' | 'undo') {
    if (mutation.current || !canRepost) return
    mutation.current = true
    setBusy(true)
    setError('')
    try {
      if (kind === 'undo') {
        const response = await undoRepost(request, post.id)
        if (!response.ok) throw new PostMutationHttpError(response.status, 'Không thể bỏ đăng lại. Vui lòng thử lại.')
        if (!mounted.current) return
        if (removedId) onRemoved?.(removedId)
        onUpdated({ ...post, myRepostId: undefined, repostCount: Math.max(0, (post.repostCount ?? 0) - 1) })
      } else {
        const response = await publishRepost(request, post.id, kind, kind === 'quote' ? draft.trim() : '')
        if (!response.ok) throw new PostMutationHttpError(response.status, response.status === 404
          ? 'Bài viết gốc không còn khả dụng.'
          : 'Không thể đăng lại bài viết. Vui lòng thử lại.')
        const updated = await response.json() as Post
        if (!mounted.current) return
        onUpdated(updated)
      }
      onChanged?.()
      setOpen(false)
      setDraft('')
      onFeedback(kind === 'undo' ? 'Đã bỏ đăng lại.' : kind === 'quote' ? 'Đã đăng bài trích dẫn.' : 'Đã đăng lại bài viết.', 'success')
    } catch (cause) {
      if (mounted.current && isUncertainPostMutationFailure(cause) && await settleUncertain(kind)) return
      const message = cause instanceof Error ? cause.message : 'Không thể thực hiện thao tác.'
      setError(message)
      if (!dialog.current?.isConnected) onFeedback(message, 'error')
    } finally {
      mutation.current = false
      if (mounted.current) setBusy(false)
    }
  }

  if (mode === "repost" && !canRepost) return null
  const trigger = <button type="button" className={`feed-share-action feed-repost-action data-[reposted=true]:text-primary ${thread ? threadPostActionClassName : compact ? compactPostActionClassName : `flex-1 ${postActionClassName}`}`} data-reposted={mode !== 'share' && Boolean(removedId)} aria-haspopup={mode === "repost" ? "menu" : "dialog"}
      aria-expanded={mode === 'repost' ? menuOpen : open} disabled={busy} aria-label={trUi(mode === "repost" ? "feed.repostNow" : "feed.sharePost")} onClick={() => { setError(''); setQuote(false); if (mode !== 'repost') setOpen(true) }}>
      {mode === "repost" ? <Repeat2 size={18} aria-hidden="true" /> : mode === "share" ? <Send size={18} aria-hidden="true" /> : compact ? <Forward size={18} aria-hidden="true" /> : <Share size={18} aria-hidden="true" />}{mode !== "share" && (!compact || Boolean(post.repostCount)) && <span>{compact ? formatPostActionCount(post.repostCount ?? 0, locale) : trUi("common.share")}</span>}
    </button>
  return <>
    {mode === 'repost' ? <DropdownMenu open={menuOpen} onOpenChange={setMenuOpen} modal={false}>
      <DropdownMenuTrigger asChild>{trigger}</DropdownMenuTrigger>
      <DropdownMenuContent container={portalContainer} align="start" className="min-w-48" onCloseAutoFocus={(event) => { if (dialog.current?.open) event.preventDefault() }}>
        <DropdownMenuItem disabled={busy} onSelect={() => void submit(removedId ? 'undo' : 'quick')}>
          <Repeat2 size={18} aria-hidden="true" />{trUi(removedId ? 'feed.undoRepost' : 'feed.repostNow')}
        </DropdownMenuItem>
        <DropdownMenuItem disabled={busy} onSelect={() => { setQuote(true); setOpen(true) }}>
          <Quote size={18} aria-hidden="true" />{trUi('feed.repostWithText')}
        </DropdownMenuItem>
      </DropdownMenuContent>
    </DropdownMenu> : trigger}
    {open && <dialog ref={dialog} aria-labelledby={title} aria-busy={busy}
      className="fixed inset-0 m-auto w-[calc(100%-2rem)] max-w-md max-h-[calc(100dvh-2rem)] overflow-auto rounded-2xl border border-border bg-card p-5 text-card-foreground shadow-xl backdrop:bg-black/50"
      onCancel={(event) => { event.preventDefault(); if (!busy) setOpen(false) }}>
      <div className="grid gap-3">
        <h2 id={title} className="text-lg font-semibold">{quote ? trUi("feed.repostWithText") : trUi(mode === "repost" ? "feed.repostNow" : "feed.sharePost")}</h2>
        {quote ? <form className="grid gap-3" onSubmit={(event) => { event.preventDefault(); if (count > 0 && count <= 5000) void submit('quote') }}>
          <label className="grid gap-2">{trUi('feed.quoteOpinion')}
            <textarea className="min-h-24 w-full resize-y rounded-lg border border-border bg-background p-3 text-foreground"
              value={draft} maxLength={10000} onChange={(event) => setDraft(event.target.value)} disabled={busy} />
          </label>
          <div className="rounded-xl border border-border p-3">
            <div className="flex items-center gap-2">
              <UserAvatar username={post.author} name={post.authorDisplayName || post.author} className="feed-repost-dialog-avatar size-7 shrink-0 rounded-full" />
              <span className="text-sm font-semibold">{post.authorDisplayName || post.author}</span>
            </div>
            <p className="m-0 mt-2 line-clamp-5 whitespace-pre-wrap break-words text-sm">{parsePostExtras(post.content).caption}</p>
            <MediaAttachmentsView items={post.attachments} />
          </div>
          <span className="text-sm text-muted-foreground">{formatUiNumber(count, locale)} / {formatUiNumber(5000, locale)}</span>
          <Button type="submit" disabled={busy || count === 0 || count > 5000}>{trUi('feed.publishQuote')}</Button>
        </form> : <>
          {mode !== "share" && canRepost && <>
            <Button type="button" variant="outline" disabled={busy} onClick={() => void submit(removedId ? 'undo' : 'quick')}>
              <Repeat2 aria-hidden="true" />{trUi(removedId ? 'feed.undoRepost' : 'feed.repostNow')}
            </Button>
            <Button type="button" variant="outline" disabled={busy} onClick={() => setQuote(true)}>
              <Quote aria-hidden="true" />{trUi("feed.repostWithText")}</Button>
          </>}
          {mode !== "repost" && onShareToChat && post.visibility !== 'private' && <Button type="button" variant="outline" disabled={busy}
            onClick={() => { setOpen(false); onShareToChat(link()) }}>
            <MessageCircle aria-hidden="true" />{trUi('feed.shareToChat')}
          </Button>}
          {mode !== "repost" && <Button type="button" variant="outline" disabled={busy} onClick={() => void copyLink()}>
            <Copy aria-hidden="true" />{trUi("feed.copyLink")}</Button>}
        </>}
        {error && <p role="alert" className="text-sm text-destructive">{error}</p>}
        <Button type="button" variant="ghost" disabled={busy} onClick={() => setOpen(false)}>{trUi("common.cancel")}</Button>
      </div>
    </dialog>}
  </>
}