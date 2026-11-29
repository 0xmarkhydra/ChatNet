import { useUiTranslation, useUiLocale } from '@/shared/i18n/locale'
import { useEffect, useRef, useState, type PointerEvent as ReactPointerEvent } from 'react'
import { Heart, ThumbsUp } from 'lucide-react'
import type { Post } from '../types'
import { reactionOptions, reactionLabel } from '../../../shared/utils/reactions'
import { burstPostHearts } from '../utils/postHeartBurst'
import { compactPostActionClassName, formatPostActionCount } from './postCompactActions'
import '../styles/feed-actions.css'

// Animate the glyph, not its hit target: hovering never shifts the popup layout.
const reactionMotion: Record<string, Keyframe[]> = {
  '👍': [{ transform: 'rotate(0) scale(1)' }, { transform: 'rotate(-17deg) scale(1.12)' }, { transform: 'rotate(8deg) scale(1.06)' }, { transform: 'rotate(0) scale(1)' }],
  '❤️': [{ transform: 'scale(1)' }, { transform: 'scale(1.22)' }, { transform: 'scale(.96)' }, { transform: 'scale(1.14)' }, { transform: 'scale(1)' }],
  '😂': [{ transform: 'rotate(0)' }, { transform: 'rotate(-13deg) translateY(-2px)' }, { transform: 'rotate(13deg)' }, { transform: 'rotate(-8deg)' }, { transform: 'rotate(0)' }],
  '😮': [{ transform: 'scale(1)' }, { transform: 'scale(.9,1.18)' }, { transform: 'scale(1.08,.94)' }, { transform: 'scale(1)' }],
  '😢': [{ transform: 'rotate(0)' }, { transform: 'rotate(-10deg) translateY(2px)' }, { transform: 'rotate(6deg)' }, { transform: 'rotate(0)' }],
  '😡': [{ transform: 'translateX(0)' }, { transform: 'translateX(-3px) rotate(-7deg)' }, { transform: 'translateX(3px) rotate(7deg)' }, { transform: 'translateX(-2px)' }, { transform: 'translateX(0)' }],
}

function playReactionMotion(event: ReactPointerEvent<HTMLButtonElement>, emoji: string) {
  if (event.pointerType !== 'mouse' || window.matchMedia('(prefers-reduced-motion: reduce)').matches) return
  const glyph = event.currentTarget.querySelector<HTMLElement>('[data-reaction-glyph]')
  if (!glyph?.animate) return
  glyph.getAnimations?.().forEach(animation => animation.cancel())
  glyph.animate(reactionMotion[emoji], { duration: 620, easing: 'ease-in-out' })
}

type ReactionPost = Pick<Post, 'liked' | 'myReaction'> & Partial<Pick<Post, 'likes'>>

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
  const host = useRef<HTMLDivElement>(null)
  const holdTimer = useRef<ReturnType<typeof setTimeout> | null>(null)
  const closeTimer = useRef<ReturnType<typeof setTimeout> | null>(null)
  const ignoreNextClick = useRef(false)
  const visible = open && !busy
  const selected = post.myReaction || (post.liked ? '👍' : '')
  const label = reactionLabel(selected || '👍', trUi)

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
    cancelHold()
    cancelClose()
    setOpen(false)
    if (emoji === '❤️' && selected !== emoji) burstPostHearts(button)
    void react(post, emoji)
  }

  return (
    <div className={compact ? 'relative flex-none min-w-0' : 'feed-reaction-control relative min-w-0'} ref={host}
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
        className={compact ? `feed-post-like feed-like-button ${compactPostActionClassName}${selected ? ' is-liked text-reaction-like! hover:bg-reaction-like-hover!' : ''}` : selected ? 'feed-reaction-primary liked' : 'feed-reaction-primary'}
        disabled={busy}
        aria-label={compact ? (selected ? trUi('common.ui.unlikePost') : trUi('common.ui.likePost')) : label}
        aria-pressed={Boolean(selected)}
        aria-busy={busy}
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
          choose(compact ? selected || '❤️' : '👍', event.currentTarget)
        }}
      >
        {selected === '❤️' ? <Heart size={20} fill="currentColor" aria-hidden="true" />
          : selected && selected !== '👍' ? <span aria-hidden="true">{selected}</span>
          : <ThumbsUp size={20} fill={selected === '👍' ? 'currentColor' : 'none'} aria-hidden="true" />}
        <span>{compact ? formatPostActionCount(count, locale) : label}</span>
        {!compact && showCount && Boolean(post.likes) && <b>{post.likes}</b>}
      </button>
      <div role="group" aria-label={trUi("feed.postReaction")} aria-hidden={!visible} inert={!visible}
        className={`absolute bottom-full left-0 z-50 flex w-max max-w-[calc(100vw-1.5rem)] origin-bottom-left items-center gap-1.5 rounded-full border border-border-subtle bg-card px-2 py-1.5 shadow-ui-md app-desktop:gap-2 app-desktop:px-3 app-desktop:py-2 transition-[opacity,translate,scale,visibility] duration-200 ease-out motion-reduce:transition-none ${visible ? 'visible translate-y-0 scale-100 opacity-100' : 'invisible pointer-events-none translate-y-2 scale-95 opacity-0'}`}>
          {reactionOptions.map(({ emoji }, index) => (
            <button type="button" key={emoji} aria-label={reactionLabel(emoji, trUi)} aria-pressed={selected === emoji}
              title={reactionLabel(emoji, trUi)}
              onPointerEnter={event => playReactionMotion(event, emoji)}
              className="grid! size-10! app-desktop:size-12! min-h-0! min-w-0! shrink-0 place-items-center rounded-full! border-0! bg-transparent! p-0! leading-none cursor-pointer transition-transform duration-250 ease-out motion-safe:hover:-translate-y-1.5 motion-safe:hover:scale-110 motion-safe:active:scale-95 motion-reduce:transition-none focus-visible:outline-2 focus-visible:outline-ring"
              onClick={event => choose(emoji, event.currentTarget)}>
              <span aria-hidden="true" className={`grid place-items-center transition-[opacity,translate,scale] duration-250 ease-out motion-reduce:transition-none ${visible ? 'translate-y-0 scale-100 opacity-100' : 'translate-y-2 scale-75 opacity-0'}`}
                style={{ transitionDelay: visible ? `${index * 22}ms` : '0ms' }}>
                <span data-reaction-glyph className={`grid size-8 app-desktop:size-10 place-items-center rounded-full leading-none text-[32px]! app-desktop:text-[40px]! ${emoji === '👍' ? 'bg-primary text-primary-foreground' : emoji === '❤️' ? 'bg-danger text-white' : ''}`}>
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