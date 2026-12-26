import type { ReactNode } from 'react'
import { ArrowUpRight, MessageCircleMore, SearchX, UsersRound } from 'lucide-react'

/** Presentational primitives for consistent Sovo mobile and desktop screens. */
export function SocoSectionHeading({
  eyebrow,
  title,
  description,
  action,
  className = '',
}: {
  eyebrow?: string
  title: string
  description?: string
  action?: ReactNode
  className?: string
}) {
  return (
    <header className={`soco-section-heading ${className}`}>
      <div className="soco-section-heading-copy">
        {eyebrow && <span className="soco-eyebrow">{eyebrow}</span>}
        <h2>{title}</h2>
        {description && <p>{description}</p>}
      </div>
      {action && <div className="soco-section-heading-action">{action}</div>}
    </header>
  )
}

const DEFAULT_EMPTY_MASCOTS = {
  chat: '/stickers/sovi/clean/sovi-hi.webp',
  friends: '/stickers/sovi/clean/sovi-love.webp',
  search: '/stickers/sovi/clean/meme-dramatic-zoom.webp',
} as const

export function SocoEmptyState({
  kind = 'search',
  title,
  description,
  action,
  mascotSrc,
  showIconOnly = false,
}: {
  kind?: 'chat' | 'friends' | 'search'
  title: string
  description?: string
  action?: ReactNode
  mascotSrc?: string
  showIconOnly?: boolean
}) {
  const Icon = kind === 'chat' ? MessageCircleMore : kind === 'friends' ? UsersRound : SearchX
  const artSrc = showIconOnly ? undefined : (mascotSrc ?? DEFAULT_EMPTY_MASCOTS[kind])
  return (
    <div className="soco-empty-state" role="status">
      {artSrc ? (
        <img
          src={artSrc}
          alt=""
          draggable={false}
          loading="lazy"
          decoding="async"
          className="mb-ui-2 size-20 select-none object-contain"
        />
      ) : (
        <div className="soco-empty-state-icon"><Icon size={27} strokeWidth={1.8} aria-hidden="true" /></div>
      )}
      <strong>{title}</strong>
      {description && <p>{description}</p>}
      {action && <div className="soco-empty-action">{action}</div>}
    </div>
  )
}

export function SocoTextAction({
  children,
  onClick,
  label,
}: {
  children: ReactNode
  onClick: () => void
  label?: string
}) {
  return (
    <button type="button" className="soco-text-action" onClick={onClick} aria-label={label}>
      {children}
      <ArrowUpRight size={16} strokeWidth={2} aria-hidden="true" />
    </button>
  )
}
