import { useUiTranslation } from '@/shared/i18n/locale'
import { useContext, useEffect, useMemo, useRef, useState, type CSSProperties } from 'react'
import { createSessionMutationEngine } from '../../../shared/lib/mutationEngine'
import { isUncertainPostMutationFailure, PostMutationHttpError, readAuthoritativePostAfterFailure } from '../utils/postMutationReconciliation'
import { useLatest } from '../../../shared/hooks/useLatest'
import { useScopedState } from '../../../shared/hooks/useScopedState'
import { createPortal } from 'react-dom'
import { ModalPortalContext } from '../../../shared/ui/modalPortalContext'
import { postShareUrl } from '../utils/postSharing'
import { Bookmark, BookmarkPlus, Copy, Ellipsis, Flag, Pencil, Share2, Trash2, X } from 'lucide-react'
import '../styles/feed-actions.css'
import { threadPostActionClassName } from './postCompactActions'
import { SaveToCollectionDialog } from '@/features/collection-save'
import { SessionContext } from '@/shared/context/SessionContext'

export type FeedActionPost = {
  id: number
  author: string
  content: string
  visibility?: 'public' | 'friends' | 'private'
  background?: string
  saved?: boolean
  repostKind?: 'quick' | 'quote'
  attachments?: unknown[]
}
type Feedback = (message: string, kind?: 'success' | 'error') => void
type Props<P extends FeedActionPost> = {
  post: P
  mine: boolean
  saveOnly?: boolean
  request: (path: string, options?: RequestInit) => Promise<Response>
  onUpdated: (post: P) => void
  onDeleted: (id: number) => void
  onFeedback: Feedback
  onEdit?: (post: P) => void
}
const reasons = ['Nội dung spam', 'Quấy rối hoặc xúc phạm', 'Lừa đảo hoặc giả mạo', 'Thông tin gây hiểu lầm', 'Nội dung không phù hợp']

async function sharePost(id: number, author: string, feedback: Feedback, copyOnly = false) {
  try {
    const url = postShareUrl(id, window.location, author)
    if (!copyOnly && navigator.share) {
      await navigator.share({ title: 'Bài viết ChatNet', url })
    } else {
      await navigator.clipboard.writeText(url)
      feedback('Đã sao chép liên kết bài viết.', 'success')
    }
  } catch (error) {
    if ((error as Error).name !== 'AbortError') feedback('Không thể chia sẻ bài viết.', 'error')
  }
}

export default function FeedPostActions<P extends FeedActionPost>({ post, mine, request, onUpdated, onDeleted, onFeedback, onEdit, saveOnly = false }: Props<P>) {
  const trUi = useUiTranslation()

  const quickRepost = post.repostKind === 'quick'
  const deleteLabel = quickRepost ? 'Bỏ đăng lại' : 'Xóa bài viết'
  const portalContainer = useContext(ModalPortalContext)
  const session = useContext(SessionContext)
  const [collectionOpen, setCollectionOpen] = useScopedState<boolean>(post.id, false)
  const trigger = useRef<HTMLButtonElement>(null)
  const panel = useRef<HTMLElement>(null)
  const [open, setOpen] = useState(false)
  const [screenPosition, setScreenPosition] = useState({ top: 0, left: 0 })
  const [screen, setScreen] = useState<'options' | 'report' | 'delete'>('options')
  const [reason, setReason] = useState(reasons[0])
  const [busy, setBusy] = useState(false)
  const actionInFlight = useRef(false)
  const [savedPreview, setSavedPreview] = useScopedState<boolean | null>(post.id, null)
  const saveMutations = useMemo(() => createSessionMutationEngine(), [])
  const visit = useMemo(() => ({ id: post.id }), [post.id])
  const latestVisit = useLatest(visit)
  const latestPost = useLatest(post)
  const saved = savedPreview ?? Boolean(post.saved)

  useEffect(() => {
    if (!open) return
    const element = panel.current
    if (!element) return
    const focusable = () => Array.from(
      element.querySelectorAll<HTMLElement>('button:not(:disabled), select:not(:disabled)'),
    ).filter(control => control.tabIndex >= 0)
    if (!element.contains(document.activeElement)) (focusable()[0] ?? element).focus()

    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        event.preventDefault()
        event.stopPropagation()
        if (!busy) {
          setOpen(false)
          trigger.current?.focus()
        }
        return
      }
      if (event.key !== 'Tab') return
      const controls = focusable()
      const first = controls[0]
      const last = controls[controls.length - 1]
      const active = document.activeElement
      if (!controls.some(control => control === active) || active === (event.shiftKey ? first : last)) {
        event.preventDefault()
        const target = (event.shiftKey ? last : first) ?? element
        target.focus()
      }
    }
    window.addEventListener('keydown', onKey, true)
    return () => window.removeEventListener('keydown', onKey, true)
  }, [open, screen, busy])

  function close() {
    setOpen(false)
    setScreen('options')
    trigger.current?.focus()
  }
  function openOptions() {
    if (open) { close(); return }
    const bounds = trigger.current?.getBoundingClientRect()
    setScreenPosition({
      top: Math.max(12, Math.min((bounds?.bottom ?? 60) + 6, window.innerHeight - 390)),
      left: Math.max(12, Math.min((bounds?.right ?? window.innerWidth) - 330, window.innerWidth - 342)),
    })
    setScreen('options')
    setOpen(true)
  }
  function startEdit() {
    close()
    onEdit?.(post)
  }
  async function send(path: string, options: RequestInit) {
    const response = await request(path, options)
    if (!response.ok) {
      const data = await response.json().catch(() => ({})) as { error?: string }
      throw new PostMutationHttpError(response.status, data.error || 'Không thể thực hiện thao tác.')
    }
    return response
  }
  async function act(action: () => Promise<void>) {
    if (actionInFlight.current) return
    actionInFlight.current = true
    setBusy(true)
    try { await action() }
    catch (error) { onFeedback(error instanceof Error ? error.message : 'Thao tác thất bại.', 'error') }
    finally { actionInFlight.current = false; setBusy(false) }
  }
  async function deletePost() {
    await act(async () => {
      await send('/api/posts/' + post.id, { method: 'DELETE' })
      close()
      onDeleted(post.id)
      onFeedback(quickRepost ? 'Đã bỏ đăng lại.' : 'Đã xóa bài viết.', 'success')
    })
  }
  async function savePost() {
    await act(async () => {
      const isCurrent = () => latestVisit.current === visit
      try {
        try {
          await saveMutations.runOptimistic(`save:${post.id}`, {
            isCurrent,
            // /save is a toggle: never automatically repeat an ambiguous POST.
            preview: () => setSavedPreview(!saved),
            request: async () => {
              const response = await send('/api/posts/' + post.id + '/save', { method: 'POST' })
              const updated = await response.json() as P
              if (updated.id !== post.id || typeof updated.saved !== 'boolean')
                throw new Error('Chưa xác nhận được trạng thái lưu bài viết.')
              return updated
            },
            commit: updated => {
              onUpdated(updated)
              close()
              onFeedback(updated.saved ? 'Đã lưu bài viết.' : 'Đã bỏ lưu bài viết.', 'success')
            },
            rollback: () => setSavedPreview(null),
          })
        } catch (error) {
          if (isCurrent() && isUncertainPostMutationFailure(error)) {
            // The toggle may have committed before its reply was lost; only
            // the contract's authoritative GET may settle it, never a resend.
            const confirmed = await saveMutations.reconcile({
              method: 'POST',
              path: '/api/posts/' + post.id + '/save',
              isCurrent,
              read: () => readAuthoritativePostAfterFailure(request, post.id),
              commit: value => {
                if (value && typeof value.saved === 'boolean')
                  onUpdated({ ...latestPost.current, saved: value.saved })
              },
            }).catch(() => null)
            if (!isCurrent()) return
            if (confirmed && typeof confirmed.saved === 'boolean') {
              onFeedback(confirmed.saved === !saved
                ? trUi('feed.saveVerified')
                : trUi('feed.saveUnconfirmed'),
                confirmed.saved === !saved ? 'success' : 'error')
              return
            }
          }
          throw error
        }
      } finally {
        // Confirmed server data (or the rolled-back prop) becomes authoritative.
        setSavedPreview(null)
      }
    })
  }
  async function reportPost() {
    await act(async () => {
      await send('/api/feed/reports', {
        method: 'POST', headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ targetType: 'post', targetId: post.id, reason }),
      })
      close()
      onFeedback('Đã gửi báo cáo.', 'success')
    })
  }

  if (saveOnly) return <button type="button" aria-pressed={saved} aria-label={trUi(saved ? "feed.unsavePost" : "feed.savePost")} disabled={busy}
    className={`${threadPostActionClassName}`} onClick={() => void savePost()}><Bookmark size={20} fill={saved ? "currentColor" : "none"} aria-hidden="true" /></button>

  return (
    <div className="feed-actions-root relative shrink-0">
      <button ref={trigger} className="post-more inline-grid min-h-10 min-w-10 touch-manipulation place-items-center rounded-full border-0 bg-transparent px-1 py-0 text-muted-foreground hover:bg-secondary hover:text-primary aria-expanded:bg-secondary aria-expanded:text-primary" type="button" aria-label={trUi("feed.postOptions")}
        aria-haspopup="dialog" aria-expanded={open} onClick={openOptions}>
        <Ellipsis size={21} />
      </button>
      {open && createPortal(
        <div className="feed-actions-overlay pointer-events-none fixed inset-0 z-feed-overlay" data-feed-options={post.id}>
          <button type="button" className="feed-actions-backdrop pointer-events-auto absolute inset-0 m-0 size-full cursor-default border-0 bg-transparent p-0 app-mobile:bg-[rgba(15,23,42,0.35)]" tabIndex={-1}
            aria-label={trUi("common.ui.closeOptions")} onClick={close} />
          <section ref={panel} tabIndex={-1} className="feed-actions-panel pointer-events-auto fixed top-(--menu-top) left-(--menu-left) box-border max-h-[min(80dvh,560px)] w-[min(330px,calc(100vw-24px))] overflow-y-auto overscroll-contain rounded-[--spacing(5)] border border-border-subtle bg-card/98 p-2.25 text-foreground shadow-[0_18px_55px_rgba(20,39,83,0.21)] backdrop-blur-[--spacing(4.5)] app-mobile:top-auto app-mobile:right-2.5 app-mobile:bottom-[max(12px,env(safe-area-inset-bottom))] app-mobile:left-2.5 app-mobile:max-h-[calc(85dvh-env(safe-area-inset-bottom))] app-mobile:w-auto app-mobile:rounded-[--spacing(6.5)] app-mobile:bg-card app-mobile:px-3 app-mobile:pt-2.5 app-mobile:pb-3.75 app-mobile:shadow-[0_-10px_40px_rgba(16,24,54,0.2)]" role="dialog" aria-modal="true" aria-label={trUi("feed.postOptions")}
            style={{ '--menu-top': `${screenPosition.top}px`, '--menu-left': `${screenPosition.left}px` } as CSSProperties}>
            <div className="feed-actions-grabber mx-auto mt-0.5 mb-3 hidden h-1.25 w-9.5 rounded-full bg-border app-mobile:block" aria-hidden="true" />
            <div className="feed-actions-header flex items-center justify-between gap-3 px-2.25 pt-2 pb-2.75">
              <strong className="text-[length:--spacing(3.75)] font-[750] app-mobile:text-[length:var(--text-base)]">{screen === 'report' ? trUi("feed.reportPost") : screen === 'delete' ? quickRepost ? 'Xác nhận bỏ đăng lại' : trUi("common.deleteConfirm") : trUi("feed.postOptions")}</strong>
              <button type="button" className="grid size-8 place-items-center rounded-full border-0 bg-muted text-muted-foreground" onClick={close} aria-label={trUi("common.close")}><X size={19} /></button>
            </div>
            {screen === 'delete' ? (
              <div className="feed-actions-editor flex flex-col gap-3.25 px-2 pt-1.25 pb-2.5">
                <p className="feed-delete-warning mx-0 mt-0.75 mb-1.75 text-sm leading-[1.6] text-muted-foreground">{quickRepost ? 'Bài viết gốc sẽ không bị xóa.' : 'Bài viết và các bình luận sẽ bị xóa vĩnh viễn. Bạn có chắc muốn xóa?'}</p>
                <div className="feed-actions-footer mt-0.5 flex justify-end gap-2">
                  <button type="button" className="min-h-10.5 rounded-xl border-0 px-3.75 py-2.5 disabled:opacity-50 bg-secondary text-foreground" onClick={() => setScreen('options')}>{trUi("common.cancel")}</button>
                  <button type="button" className="feed-confirm-delete min-h-10.5 rounded-xl border-0 px-3.75 py-2.5 disabled:opacity-50 bg-danger text-primary-foreground" disabled={busy}
                    onClick={() => void deletePost()}>{deleteLabel}</button>
                </div>
              </div>
            ) : screen === 'report' ? (
              <div className="feed-actions-editor flex flex-col gap-3.25 px-2 pt-1.25 pb-2.5">
                <label className="flex flex-col gap-1.75 text-[length:--spacing(3.25)] font-semibold">Lý do báo cáo
                  <select className="box-border w-full max-w-full rounded-xl border border-border bg-surface-input p-2.75 text-foreground [font:inherit]" value={reason} onChange={event => setReason(event.target.value)}>
                    {reasons.map(value => <option key={value}>{value}</option>)}
                  </select>
                </label>
                <div className="feed-actions-footer mt-0.5 flex justify-end gap-2">
                  <button type="button" className="min-h-10.5 rounded-xl border-0 px-3.75 py-2.5 disabled:opacity-50 bg-secondary text-foreground" onClick={() => setScreen('options')}>{trUi("common.cancel")}</button>
                  <button type="button" className="min-h-10.5 rounded-xl border-0 px-3.75 py-2.5 disabled:opacity-50 bg-linear-[120deg] from-(--soco-blue) to-(--soco-violet) text-primary-foreground" disabled={busy} onClick={() => void reportPost()}>{trUi("feed.sendReport")}</button>
                </div>
              </div>
            ) : (
              <div className="feed-actions-list flex flex-col gap-0.75">
                <button type="button" className="flex min-h-11.25 w-full items-center gap-3.25 rounded-[--spacing(3.25)] border-0 bg-transparent px-3.25 py-3 text-left app-mobile:min-h-12.5 app-mobile:p-3.25 disabled:opacity-50 text-foreground hover:bg-secondary hover:text-primary focus-visible:bg-secondary focus-visible:text-primary" disabled={busy} onClick={() => void savePost()}>
                  <Bookmark size={19} /><span className="text-[length:var(--text-sm)] font-medium">{saved ? trUi("feed.unsavePost") : trUi("feed.savePost")}</span>
                </button>
                {session && <button type="button" className="flex min-h-11.25 w-full items-center gap-3.25 rounded-[--spacing(3.25)] border-0 bg-transparent px-3.25 py-3 text-left app-mobile:min-h-12.5 app-mobile:p-3.25 disabled:opacity-50 text-foreground hover:bg-secondary hover:text-primary focus-visible:bg-secondary focus-visible:text-primary" disabled={busy} onClick={() => { close(); setCollectionOpen(true) }}>
                  <BookmarkPlus size={19} /><span className="text-[length:var(--text-sm)] font-medium">{trUi('profile.boardSaveTo')}</span>
                </button>}
                <button type="button" className="flex min-h-11.25 w-full items-center gap-3.25 rounded-[--spacing(3.25)] border-0 bg-transparent px-3.25 py-3 text-left app-mobile:min-h-12.5 app-mobile:p-3.25 disabled:opacity-50 text-foreground hover:bg-secondary hover:text-primary focus-visible:bg-secondary focus-visible:text-primary" onClick={() => { close(); void sharePost(post.id, post.author, onFeedback) }}>
                  <Share2 size={19} /><span className="text-[length:var(--text-sm)] font-medium">{trUi("feed.sharePost")}</span></button>
                <button type="button" className="flex min-h-11.25 w-full items-center gap-3.25 rounded-[--spacing(3.25)] border-0 bg-transparent px-3.25 py-3 text-left app-mobile:min-h-12.5 app-mobile:p-3.25 disabled:opacity-50 text-foreground hover:bg-secondary hover:text-primary focus-visible:bg-secondary focus-visible:text-primary" onClick={() => { close(); void sharePost(post.id, post.author, onFeedback, true) }}>
                  <Copy size={19} /><span className="text-[length:var(--text-sm)] font-medium">{trUi("feed.copyLink")}</span></button>
                {mine ? (
                  <>
                    <div className="feed-actions-separator mx-2.25 my-1.25 h-px bg-border-subtle" />
                    {onEdit && <button type="button" className="flex min-h-11.25 w-full items-center gap-3.25 rounded-[--spacing(3.25)] border-0 bg-transparent px-3.25 py-3 text-left app-mobile:min-h-12.5 app-mobile:p-3.25 disabled:opacity-50 text-foreground hover:bg-secondary hover:text-primary focus-visible:bg-secondary focus-visible:text-primary" onClick={startEdit}><Pencil size={19} /><span className="text-[length:var(--text-sm)] font-medium">{trUi("feed.editPost")}</span></button>}
                    <button type="button" className="danger flex min-h-11.25 w-full items-center gap-3.25 rounded-[--spacing(3.25)] border-0 bg-transparent px-3.25 py-3 text-left app-mobile:min-h-12.5 app-mobile:p-3.25 disabled:opacity-50 text-danger hover:bg-danger/10 focus-visible:bg-secondary focus-visible:text-primary" onClick={() => setScreen('delete')}>
                      <Trash2 size={19} /><span className="text-[length:var(--text-sm)] font-medium">{deleteLabel}</span>
                    </button>
                  </>
                ) : (
                  <>
                    <div className="feed-actions-separator mx-2.25 my-1.25 h-px bg-border-subtle" />
                    <button type="button" className="flex min-h-11.25 w-full items-center gap-3.25 rounded-[--spacing(3.25)] border-0 bg-transparent px-3.25 py-3 text-left app-mobile:min-h-12.5 app-mobile:p-3.25 disabled:opacity-50 text-foreground hover:bg-secondary hover:text-primary focus-visible:bg-secondary focus-visible:text-primary" onClick={() => setScreen('report')}><Flag size={19} /><span className="text-[length:var(--text-sm)] font-medium">{trUi("feed.reportPost")}</span></button>
                  </>
                )}
              </div>
            )}
          </section>
        </div>,
        portalContainer ?? document.body,
      )}
      {collectionOpen && <SaveToCollectionDialog request={request} reference={{ placeId: null, postId: post.id }} title={post.content.trim().slice(0, 140) || trUi('feed.post')}
        onClose={() => { setCollectionOpen(false); trigger.current?.focus() }} onSaved={message => onFeedback(message, 'success')} />}
    </div>
  )
}