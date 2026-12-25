import { Link, useInRouterContext } from 'react-router-dom'
import { Luggage, Users, X } from 'lucide-react'
import { useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { profilePath } from '@/shared/utils/profilePath'
import { parseTrip, tripDays, tripStatus, type TripStatus } from '../utils/postTrip'
import { formatTripDates } from '../utils/formatTripDates'

const STATUS: Record<TripStatus, { key: 'feed.tripStatusPast' | 'feed.tripStatusOngoing' | 'feed.tripStatusUpcoming'; tone: string }> = {
  past: { key: 'feed.tripStatusPast', tone: 'bg-muted text-muted-foreground' },
  ongoing: { key: 'feed.tripStatusOngoing', tone: 'bg-success/10 text-success' },
  upcoming: { key: 'feed.tripStatusUpcoming', tone: 'bg-primary/10 text-primary' },
}

/** Compact trip card for a post: title, destination, dates, and a link to the author's journey. */
export default function PostTripBlock({ trip, author, className = '', onRemove }: { trip: string; author: string; className?: string; onRemove?: () => void }) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const routed = useInRouterContext()
  const parsed = parseTrip(trip)
  if (!parsed) return null
  const days = tripDays(parsed)
  const dates = formatTripDates(parsed, locale)
  const status = tripStatus(parsed)
  const companion = parsed.lookingForCompanion && status !== 'past'
  const href = profilePath(author, 'travel')
  const linkClass = 'shrink-0 text-xs font-medium text-primary hover:underline'
  return (
    <div data-slot="post-trip" className={`flex min-w-0 items-center gap-3 rounded-lg border border-border-subtle bg-card px-3 py-2.5 ${className}`}>
      <span className="grid size-9 shrink-0 place-items-center rounded-lg bg-primary/10 text-primary"><Luggage size={18} aria-hidden="true" /></span>
      <div className="grid min-w-0 flex-1 gap-0.5">
        <span className="flex min-w-0 items-center gap-2">
          <strong className="min-w-0 truncate text-sm text-foreground">{parsed.title}</strong>
          {status && <span data-slot="post-trip-status" className={`shrink-0 rounded-full px-2 py-0.5 text-ui-fine font-medium ${STATUS[status].tone}`}>{t(STATUS[status].key)}</span>}
        </span>
        <span className="min-w-0 truncate text-xs text-muted-foreground">{[parsed.destination, dates, days ? t('feed.tripDays', { count: days }) : ''].filter(Boolean).join(' · ')}</span>
        {companion && <span data-slot="post-trip-companion" className="inline-flex min-w-0 items-center gap-1 justify-self-start rounded-full bg-warning/10 px-2 py-0.5 text-ui-fine font-medium text-warning"><Users size={12} aria-hidden="true" className="shrink-0" /><span className="truncate">{t('feed.tripCompanion')}</span></span>}
      </div>
      {onRemove
        ? <button type="button" className="grid size-8 shrink-0 place-items-center rounded-lg border-0 bg-transparent text-muted-foreground hover:bg-secondary hover:text-foreground" aria-label={t('feed.tripClear')} onClick={onRemove}><X size={17} aria-hidden="true" /></button>
        : routed
        ? <Link to={href} className={linkClass} onClick={event => event.stopPropagation()}>{t('feed.tripView')}</Link>
        : <a href={href} className={linkClass}>{t('feed.tripView')}</a>}
    </div>
  )
}
