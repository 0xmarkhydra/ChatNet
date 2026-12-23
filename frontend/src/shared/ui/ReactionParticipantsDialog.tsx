import { useUiTranslation, type UiCopyKey } from '@/shared/i18n/locale'
import { useCallback, useEffect, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { X } from 'lucide-react'
import { reactionLabel as messageReactionLabel } from '../utils/reactions'
import UserAvatar from './UserAvatar'
import { useScopedState } from '../hooks/useScopedState'
import { userLabel } from '../utils/userLabel'
import './reaction-participants.css'

type ReactionUser = {
  userId: number
  username: string
  displayName: string
  emoji: string
}

type ReactionPage = {
  items: ReactionUser[]
  hasMore: boolean
}

type ReactionOption = { emoji: string; count: number }

export default function ReactionParticipantsDialog({
  kind,
  id,
  postId,
  onAuthorOpen,
  initialEmoji = '',
  reactions = [],
  request,
  portalContainer,
  onClose,
}: {
  kind: 'message' | 'post' | 'comment'
  id: number
  postId?: number
  onAuthorOpen?: (username: string) => void
  initialEmoji?: string
  reactions?: ReactionOption[]
  portalContainer?: HTMLElement
  request: (path: string, init?: RequestInit) => Promise<Response>
  onClose: () => void
}) {
  const trUi = useUiTranslation()

  const [selectedEmoji, setSelectedEmoji] = useState(initialEmoji)
  const reactionScope = `${kind}:${postId ?? 0}:${id}:${selectedEmoji}`
  const [users, setUsers] = useScopedState<ReactionUser[]>(reactionScope, [])
  const [hasMore, setHasMore] = useScopedState(reactionScope, false)
  const [loading, setLoading] = useScopedState(reactionScope, true)
  const [error, setError] = useScopedState<UiCopyKey | ''>(reactionScope, '')
  const pending = useRef<AbortController | null>(null)
  const requestRef = useRef(request)
  const closeRef = useRef<HTMLButtonElement>(null)
  useEffect(() => { requestRef.current = request }, [request])

  const loadPage = useCallback(async (offset: number) => {
    if (pending.current) return
    const controller = new AbortController()
    pending.current = controller
    setLoading(true)
    setError('')
    try {
      const path = kind === 'comment' ? `posts/${postId}/comments` : kind === 'message' ? 'messages' : 'posts'
      const params = new URLSearchParams({ offset: String(offset) })
      if (selectedEmoji) params.set('emoji', selectedEmoji)
      const response = await requestRef.current(`/api/${path}/${id}/reactions?${params.toString()}`, {
        cache: 'no-store',
        signal: controller.signal,
      })
      if (!response.ok) {
        throw new Error(response.status === 405 || response.status === 501
          ? 'common.ui.reactionUnsupported'
          : response.status === 403 || response.status === 404
            ? 'common.ui.reactionForbidden'
            : 'common.ui.reactionFailed')
      }
      const page = await response.json() as ReactionPage
      if (!Array.isArray(page.items)) throw new Error('common.ui.reactionInvalid')
      if (controller.signal.aborted) return
      setUsers(current => offset === 0 ? page.items : [...current, ...page.items])
      setHasMore(Boolean(page.hasMore))
    } catch (cause) {
      if (!controller.signal.aborted) {
        setError(cause instanceof Error && (cause.message === 'common.ui.reactionUnsupported' || cause.message === 'common.ui.reactionForbidden' || cause.message === 'common.ui.reactionInvalid') ? cause.message : 'common.ui.reactionFailed')
      }
    } finally {
      if (pending.current === controller) {
        pending.current = null
        setLoading(false)
      }
    }
  }, [kind, id, postId, selectedEmoji, setLoading, setError, setUsers, setHasMore])

  useEffect(() => {
    const previousFocus = document.activeElement
    const previousOverflow = document.body.style.overflow
    document.body.style.overflow = 'hidden'
    closeRef.current?.focus()
    return () => {
      pending.current?.abort()
      document.body.style.overflow = previousOverflow
      if (previousFocus instanceof HTMLElement) previousFocus.focus()
    }
  }, [])

  useEffect(() => {
    pending.current?.abort()
    pending.current = null
    void loadPage(0)
    return () => { pending.current?.abort() }
  }, [loadPage])

  const total = reactions.reduce((sum, item) => sum + item.count, 0)

  return createPortal(
    <div
      className="reaction-users-backdrop"
      role="presentation"
      onMouseDown={event => { if (event.currentTarget === event.target) onClose() }}
    >
      <section
        className="reaction-users-dialog"
        role="dialog"
        aria-modal="true"
        aria-labelledby="reaction-users-title"
        onKeyDown={event => {
          if (event.key === 'Escape') { event.preventDefault(); event.stopPropagation(); onClose() }
          if (event.key !== 'Tab') return
          const buttons = Array.from(event.currentTarget.querySelectorAll<HTMLButtonElement>('button:not(:disabled)'))
          if (buttons.length === 0) return
          if (event.shiftKey && document.activeElement === buttons[0]) {
            event.preventDefault()
            buttons[buttons.length - 1].focus()
          } else if (!event.shiftKey && document.activeElement === buttons[buttons.length - 1]) {
            event.preventDefault()
            buttons[0].focus()
          }
        }}
      >
        <header className="reaction-users-header">
          <div>
            <h2 id="reaction-users-title">{kind === 'message' ? trUi('common.ui.reactionMessage') : kind === 'comment' ? trUi("feed.commentReaction") : trUi("feed.postReaction")}</h2>
            <span>{users.length > 0 ? trUi('common.ui.reactionCount', { count: hasMore ? String(users.length) + '+' : users.length }) : trUi('common.ui.reactionList')}</span>
          </div>
          <button ref={closeRef} type="button" className="reaction-users-close" aria-label={trUi("common.ui.closeReactions")} onClick={onClose}>
            <X size={20} />
          </button>
        </header>
        {reactions.length > 0 && (
          <div className="reaction-users-tabs" role="group" aria-label={trUi("common.ui.filterReactions")}>
            <button type="button" className={!selectedEmoji ? 'is-active' : ''}
              aria-pressed={!selectedEmoji} onClick={() => setSelectedEmoji('')}>{trUi("common.all") + ' '}<span>{total}</span>
            </button>
            {reactions.filter(item => item.count > 0).map(item => (
              <button type="button" key={item.emoji}
                className={selectedEmoji === item.emoji ? 'is-active' : ''}
                aria-pressed={selectedEmoji === item.emoji}
                aria-label={trUi("common.ui.reactionPeopleCount", { v1: String(messageReactionLabel(item.emoji, trUi)), v2: String(item.count) })}
                onClick={() => setSelectedEmoji(item.emoji)}>
                {item.emoji} <span>{item.count}</span>
              </button>
            ))}
          </div>
        )}
        <div className="reaction-users-list" aria-live="polite" aria-busy={loading}>
          {users.map((user, index) => (
            <div className="reaction-users-person" key={`${user.userId}-${index}`}>
              <UserAvatar username={user.username} name={userLabel(user.displayName, user.username)} className="reaction-users-avatar" />
              <div className="reaction-users-person-name">
                {onAuthorOpen ? <button type="button" className="reaction-users-author flex-col items-start text-left" onClick={() => { onClose(); onAuthorOpen(user.username) }}><strong>{userLabel(user.displayName, user.username)}</strong><small>@{user.username}</small></button> : <><strong>{userLabel(user.displayName, user.username)}</strong><small>@{user.username}</small></>}
              </div>
              <span className="reaction-users-emoji" title={messageReactionLabel(user.emoji, trUi)} aria-label={messageReactionLabel(user.emoji, trUi)}>
                {user.emoji}
              </span>
            </div>
          ))}
          {!loading && users.length === 0 && !error && <p className="reaction-users-message">{trUi("common.ui.reactionEmpty")}</p>}
          {error && <p className="reaction-users-message reaction-users-error" role="alert">{trUi(error)}</p>}
          {loading && <p className="reaction-users-message">{trUi("common.ui.reactionLoading")}</p>}
          {!loading && (hasMore || Boolean(error)) && (
            <button type="button" className="reaction-users-more" onClick={event => {
              // Loading removes this button. Keep focus in the dialog if it was active.
              if (document.activeElement === event.currentTarget) closeRef.current?.focus()
              void loadPage(users.length)
            }}>
              {error ? trUi("common.retry") : trUi("common.seeMore")}
            </button>
          )}
        </div>
      </section>
    </div>,
    portalContainer ?? document.body,
  )
}
