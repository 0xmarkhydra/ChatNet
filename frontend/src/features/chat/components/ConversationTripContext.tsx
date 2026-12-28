import { useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { useEffect, useState } from 'react'
import { CalendarDays, MapPin, Plane, Sparkles } from 'lucide-react'
import { readTravelSnapshot, type TravelSnapshot } from '../../../shared/api/travelSnapshot'
import { tripContext } from '../utils/tripContext'

type Props = {
  request: (path: string, init?: RequestInit) => Promise<Response>
  /** The other person in a direct chat. */
  username: string
  /** The signed-in person, to notice when both are in the same place. */
  viewerUsername?: string
  onOpenJourney: () => void
}

type Loaded = { key: string; theirs: TravelSnapshot | null; mine: TravelSnapshot | null }

function shortDate(value: string, locale: string) {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value)
  if (!match) return value
  const date = new Date(Number(match[1]), Number(match[2]) - 1, Number(match[3]))
  return new Intl.DateTimeFormat(locale, { day: 'numeric', month: 'short' }).format(date)
}

/** "Bối cảnh chuyến đi": where the other person is travelling, shown at the top of the chat details column. */
export default function ConversationTripContext({ request, username, viewerUsername, onOpenJourney }: Props) {
  const trUi = useUiTranslation()
  const locale = useUiLocale()
  const key = `${username}|${viewerUsername ?? ''}`
  const [loaded, setLoaded] = useState<Loaded | null>(null)

  useEffect(() => {
    const controller = new AbortController()
    const mine = viewerUsername
      ? readTravelSnapshot(request, viewerUsername, controller.signal).catch(() => null)
      : Promise.resolve(null)
    Promise.all([readTravelSnapshot(request, username, controller.signal).catch(() => null), mine])
      .then(([theirs, own]) => { if (!controller.signal.aborted) setLoaded({ key, theirs, mine: own }) })
    return () => controller.abort()
  }, [request, username, viewerUsername, key])

  // Nothing to show until it loads, and nothing at all when their passport is private.
  if (!loaded || loaded.key !== key || !loaded.theirs) return null
  const context = tripContext(loaded.theirs, loaded.mine)
  const range = (start: string, end: string) => `${shortDate(start, locale)} – ${shortDate(end, locale)}`

  return (
    <section aria-label={trUi('chat.tripContext')}
      className="mx-3 mb-3 shrink-0 overflow-hidden rounded-ui-md border border-solid border-border-subtle bg-[linear-gradient(150deg,var(--sovo-primary-soft),var(--sovo-surface)_62%)] p-3.5 text-foreground">
      <h3 className="m-0 mb-2 flex items-center gap-1.5 text-ui-fine font-bold uppercase tracking-[.06em] text-muted-foreground">
        <Plane size={14} aria-hidden="true" />{trUi('chat.tripContext')}
      </h3>
      {context.kind === 'none' && <p className="m-0 text-ui-body text-muted-foreground">{trUi('chat.tripNone')}</p>}
      {context.kind === 'current' && <>
        <p className="m-0 flex items-center gap-1.5 text-base font-bold">
          <MapPin size={16} className="shrink-0 text-primary" aria-hidden="true" />
          <span className="truncate">{trUi('chat.tripNow', { v1: context.trip.destination })}</span>
        </p>
        <p className="mt-0.5 mb-2.5 truncate text-ui-body text-muted-foreground" title={context.trip.title}>{context.trip.title}</p>
        <div className="flex items-center justify-between text-ui-caption font-semibold text-muted-foreground">
          <span>{trUi('chat.tripDay', { v1: context.day, v2: context.totalDays })}</span>
          <span>{range(context.trip.startDate, context.trip.endDate)}</span>
        </div>
        <div className="mt-1.5 h-1.5 overflow-hidden rounded-full bg-(--sovo-surface2)" role="progressbar"
          aria-valuemin={1} aria-valuemax={context.totalDays} aria-valuenow={context.day}
          aria-label={trUi('chat.tripDay', { v1: context.day, v2: context.totalDays })}>
          <span className="block h-full rounded-full bg-[linear-gradient(90deg,var(--sovo-primary),var(--sovo-secondary))]"
            style={{ width: `${Math.round((context.day / context.totalDays) * 100)}%` }} />
        </div>
        {context.together && <p className="m-0 mt-2.5 flex items-center gap-1.5 rounded-ui-sm bg-primary/12 px-2 py-1.5 text-ui-caption font-semibold text-primary">
          <Sparkles size={14} aria-hidden="true" />{trUi('chat.tripTogether', { v1: context.trip.destination })}
        </p>}
      </>}
      {context.kind === 'upcoming' && <>
        <p className="m-0 flex items-center gap-1.5 text-base font-bold">
          <Plane size={16} className="shrink-0 text-primary" aria-hidden="true" />
          <span className="truncate">{trUi('chat.tripUpcoming', { v1: context.trip.destination })}</span>
        </p>
        <p className="m-0 mt-1 flex items-center gap-1.5 text-ui-body text-muted-foreground">
          <CalendarDays size={14} aria-hidden="true" />
          {context.daysUntil === 1 ? trUi('chat.tripTomorrow') : trUi('chat.tripInDays', { v1: context.daysUntil })}
          <span aria-hidden="true">·</span>{range(context.trip.startDate, context.trip.endDate)}
        </p>
      </>}
      <button type="button" onClick={onOpenJourney}
        className="mt-3 cursor-pointer border-0 bg-transparent p-0 text-ui-body font-semibold text-primary hover:underline focus-visible:outline-2 focus-visible:outline-primary">
        {trUi('chat.tripOpen')} →
      </button>
    </section>
  )
}
