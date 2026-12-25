import { useUiTranslation, useUiLocale } from '@/shared/i18n/locale'
import { useEffect, useRef, useState } from 'react'
import { Heart, ThumbsUp } from 'lucide-react'
import type { Post } from '../types'
import { reactionOptions, reactionLabel } from '../../../shared/utils/reactions'
import { burstPostHearts } from '../utils/postHeartBurst'
import { compactPostActionClassName, formatPostActionCount } from './postCompactActions'
import { postActionClassName } from './postCardStyles'
import '../styles/feed-actions.css'

const toneClass = 'data-[reaction-tone=like]:text-primary data-[reaction-tone=like]:hover:bg-secondary data-[reaction-tone=heart]:text-reaction-like data-[reaction-tone=heart]:hover:bg-reaction-like-hover data-[reaction-tone=angry]:text-danger data-[reaction-tone=sad]:text-info data-[reaction-tone=other]:text-warning'

type ReactionPost = Pick<Post, 'liked' | 'myReaction'> & Partial<Pick<Post, 'id' | 'likes'>>

export default function FeedReactionControl<T extends ReactionPost>({
  post, busy, react, showCount = false, count,
}: {
  post: T
  busy: boolean
  react: (post: T, emoji: string) => void | Promise<void>
  showCount?: boolean
  count?: number
}) {
  const trUi = useUiTranslation()
  const locale = useUiLocale()
  const compact = count !== undefined
  const [open, setOpen] = useState(false)
  const [pending, setPending] = useState(false)
  const [optimistic, setOptimistic] = useState<{ postId: number; emoji: string } | null>(null)
  const reactionInFlight = useRef(false)
  const host = useRef<HTMLDivElement>(null)
  const holdTimer = useRef<ReturnType<typeof setTimeout> | null>(null)
  const closeTimer = useRef<ReturnType<typeof setTimeout> | null>(null)
  const ignoreNextClick = useRef(false)
  const visible = open && !busy && !pending
  const confirmed = post.myReaction || (post.liked ? '👍' : '')
  const selected = optimistic && optimistic.postId === (post.id ?? 0) ? optimistic.emoji : confirmed
  // The shared feed preview may have already adjusted liked/likes. Count the
  // local change only when the visible boolean differs from that shared value.
  const localPreview = Boolean(optimistic && optimistic.postId === (post.id ?? 0))
  const delta = localPreview && Boolean(selected) !== post.liked ? (selected ? 1 : -1) : 0
  const visibleLikes = Math.max(0, (post.likes ?? 0) + delta)
  const visibleCount = count === undefined ? undefined : Math.max(0, count + delta)
  const label = reactionLabel(selected || '👍', trUi)
  const selectedColor = selected === '👍' ? 'like'
    : selected === '❤️' ? 'heart'
    : selected === '😡' ? 'angry'
    : selected === '😢' ? 'sad'
    : selected ? 'other' : undefined

  function cancelHold() {
    if (holdTimer.current !== null) clearTimeout(holdTimer.current)
    holdTimer.current = null
  }
  function cancelClose() {
    if (closeTimer.current !== null) clearTimeout(closeTimer.current)
    closeTimer.current = null
  }

  useEffect(() => () => {
    if (holdTimer.current !== null) clearTimeout(holdTimer.current)
    if (closeTimer.current !== null) clearTimeout(closeTimer.current)
  }, [])

  useEffect(() => {
    if (!open) return
    const closeOutside = (event: PointerEvent) => {
      if (!host.current?.contains(event.target as Node)) setOpen(false)
    }
    const escape = (event: KeyboardEvent) => {
      if (event.key === 'Escape') setOpen(false)
    }
    document.addEventListener('pointerdown', closeOutside)
    window.addEventListener('keydown', escape)
    return () => {
      document.removeEventListener('pointerdown', closeOutside)
      window.removeEventListener('keydown', escape)
    }
  }, [open])

  function choose(emoji: string, button: HTMLButtonElement) {
    if (busy || reactionInFlight.current) return
    reactionInFlight.current = true
    setPending(true)
    cancelHold()
    cancelClose()
    setOpen(false)
    if (emoji === '❤️' && selected !== emoji) burstPostHearts(button)
    const next = selected === emoji ? '' : emoji
    setOptimistic({ postId: post.id ?? 0, emoji: next })
    // The server response is authoritative; this component only owns a visual
    // preview, never retries a possibly committed toggle after a network error.
    const settle = () => {
      reactionInFlight.current = false
      setPending(false)
      setOptimistic(current => current?.postId === (post.id ?? 0) ? null : current)
    }
    try {
      // Dispatch synchronously: consumers rely on immediate mutation callbacks.
      const outcome = react(post, emoji)
      if (outcome === undefined) settle()
      else void Promise.resolve(outcome).catch(() => undefined).finally(settle)
    } catch {
      settle()
    }
  }

  return (
    <div className={compact ? 'relative flex-none min-w-0' : 'relative min-w-0'} ref={host}
      onPointerEnter={event => {
        cancelClose()
        if (event.pointerType === 'mouse' && !busy) setOpen(true)
      }}
      onPointerLeave={event => {
        if (event.pointerType !== 'mouse') return
        cancelClose()
        closeTimer.current = setTimeout(() => setOpen(false), 140)
      }}
      onFocus={() => { cancelClose(); if (!busy) setOpen(true) }}
      onBlur={event => {
        if (!event.currentTarget.contains(event.relatedTarget)) setOpen(false)
      }}
    >
      <button type="button"
        className={`feed-post-like feed-like-button ${toneClass} ${compact ? compactPostActionClassName : postActionClassName}`}
        data-reaction-tone={selectedColor}
        disabled={busy || pending}
        aria-label={selected ? trUi('common.ui.unlikePost') : trUi('common.ui.likePost')}
        aria-pressed={Boolean(selected)}
        aria-busy={busy || Boolean(optimistic && optimistic.postId === post.id)}
        aria-expanded={visible}
        onPointerDown={event => {
          ignoreNextClick.current = false
          if (event.pointerType !== 'touch' || busy) return
          cancelHold()
          holdTimer.current = setTimeout(() => {
            ignoreNextClick.current = true
            setOpen(true)
          }, 450)
        }}
        onPointerUp={cancelHold}
        onPointerCancel={() => { cancelHold(); ignoreNextClick.current = false; setOpen(false) }}
        onContextMenu={event => { event.preventDefault(); if (!busy) setOpen(true) }}
        onClick={event => {
          if (ignoreNextClick.current) { ignoreNextClick.current = false; return }
          choose(selected || '👍', event.currentTarget)
        }}
      >
        {selected === '❤️' ? <Heart size={20} fill="currentColor" aria-hidden="true" />
          : selected && selected !== '👍' ? <span aria-hidden="true" data-reaction-glyph className="grid size-icon-lg shrink-0 place-items-center feed-reaction-selected-glyph text-ui-display leading-none">{selected}</span>
          : <ThumbsUp size={20} fill={selected === '👍' ? 'currentColor' : 'none'} aria-hidden="true" />}
        {(!compact || (visibleCount ?? 0) > 0) && <span>{compact ? formatPostActionCount(visibleCount ?? 0, locale) : selected === '👍' ? trUi('feed.liked') : label}</span>}
        {!compact && showCount && visibleLikes > 0 && <b>{visibleLikes}</b>}
      </button>
      <div role="group" aria-label={trUi("feed.postReaction")} aria-hidden={!visible} inert={!visible}
        className={`absolute bottom-full left-0 z-50 flex w-max max-w-[calc(100vw-1.5rem)] origin-bottom-left items-center gap-1.5 rounded-full border border-border-subtle bg-card px-2 py-1.5 shadow-ui-md app-desktop:gap-2 app-desktop:px-3 app-desktop:py-2 transition-[opacity,scale,visibility] duration-200 ease-out motion-reduce:transition-none ${visible ? 'visible scale-100 opacity-100' : 'invisible pointer-events-none scale-95 opacity-0'}`}>
          {reactionOptions.map(({ emoji }, index) => (
            <button type="button" key={emoji} aria-label={reactionLabel(emoji, trUi)} aria-pressed={selected === emoji}
              title={reactionLabel(emoji, trUi)}
              className="feed-reaction-option grid size-control-md min-h-0 min-w-0 shrink-0 place-items-center rounded-full border-0 bg-transparent p-0 app-desktop:size-12 leading-none cursor-pointer group/reaction focus-visible:outline-2 focus-visible:outline-ring"
              onClick={event => choose(emoji, event.currentTarget)}>
              <span aria-hidden="true" className={`grid place-items-center transition-[opacity,scale] duration-250 ease-out motion-reduce:transition-none ${visible ? 'scale-100 opacity-100' : 'scale-75 opacity-0'}`}
                style={{ transitionDelay: visible ? `${index * 22}ms` : '0ms' }}>
                <span data-reaction-glyph className={`grid size-8 app-desktop:size-10 place-items-center rounded-full leading-none transition-transform duration-200 ease-out motion-safe:group-hover/reaction:scale-125 motion-safe:group-active/reaction:scale-95 motion-reduce:transition-none feed-reaction-option-glyph text-(length:--soco-space-8) app-desktop:text-(length:--soco-control-md) ${emoji === '👍' ? 'bg-primary text-primary-foreground' : emoji === '❤️' ? 'bg-danger text-white' : ''}`}>
                  {emoji === '👍' ? <ThumbsUp className="size-5 app-desktop:size-6" fill="currentColor" />
                    : emoji === '❤️' ? <Heart className="size-5 app-desktop:size-6" fill="currentColor" /> : emoji}
                </span>
              </span>
            </button>
          ))}
      </div>
    </div>
  )
}