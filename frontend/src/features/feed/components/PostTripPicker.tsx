import { useEffect, useRef, useState } from 'react'
import { Link, useInRouterContext } from 'react-router-dom'
import { ArrowLeft, Luggage, Search, X } from 'lucide-react'
import { useApi } from '@/shared/context/ApiContext'
import { useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { useLatest } from '@/shared/hooks/useLatest'
import { profilePath } from '@/shared/utils/profilePath'
import { readTravelTrips, type TravelTrip } from '../../profile/api/travelPassport'
import { serializeTrip } from '../utils/postTrip'
import { formatTripDates } from '../utils/formatTripDates'

type Load = { status: 'loading' } | { status: 'error' } | { status: 'ready'; trips: TravelTrip[]; cursor: string | null }

const fieldClass = 'w-full min-w-0 rounded-lg border border-border bg-card px-3 py-2 text-sm text-foreground outline-none placeholder:text-muted-foreground focus-visible:ring-2 focus-visible:ring-ring disabled:opacity-50'
const linkClass = 'text-xs font-medium text-primary hover:underline'
const textButton = 'border-0 bg-transparent p-0 text-xs font-medium text-primary hover:underline disabled:opacity-50'
const SEARCH_AT = 6

/** Current trip first, then shared ones, then private ones the author cannot attach. */
const rank = (trip: TravelTrip) => (trip.shared ? 0 : 2) + (trip.current ? 0 : 1)
const arrange = (trips: TravelTrip[]) => trips.map((trip, index) => ({ trip, index })).sort((a, b) => rank(a.trip) - rank(b.trip) || a.index - b.index).map(item => item.trip)

/** Lets the author attach one of their own shared trips; the choice is stored as one readable content line. */
export default function PostTripPicker({ owner, value, disabled, onChange, onClear, screen = false, open = true }: {
  owner: string
  value: string
  disabled: boolean
  onChange: (trip: string) => void
  /** Inline: remove the picker. Screen: go back to the composer. */
  onClear: () => void
  /** Full-height sub-screen inside the composer modal instead of an inline panel. */
  screen?: boolean
  open?: boolean
}) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const routed = useInRouterContext()
  const request = useLatest(useApi().apiFetch)
  const [load, setLoad] = useState<Load>({ status: 'loading' })
  const [attempt, setAttempt] = useState(0)
  const [input, setInput] = useState('')
  const [query, setQuery] = useState('')
  const [moreBusy, setMoreBusy] = useState(false)
  const [moreFailed, setMoreFailed] = useState(false)
  const [searchOpen, setSearchOpen] = useState(false)
  const generation = useRef(0)
  const searchRef = useRef<HTMLInputElement>(null)
  const href = profilePath(owner, 'travel')

  useEffect(() => {
    if (screen && open) searchRef.current?.focus()
  }, [screen, open])

  useEffect(() => {
    const timer = window.setTimeout(() => setQuery(input.trim()), 300)
    return () => window.clearTimeout(timer)
  }, [input])

  useEffect(() => {
    const controller = new AbortController()
    const mine = ++generation.current
    readTravelTrips(request.current, owner, controller.signal, undefined, { q: query })
      .then(page => { if (!controller.signal.aborted) { setLoad({ status: 'ready', trips: page.trips, cursor: page.nextCursor }); setMoreFailed(false); if (page.trips.length >= SEARCH_AT || page.nextCursor) setSearchOpen(true) } })
      .catch(() => { if (!controller.signal.aborted && mine === generation.current) setLoad({ status: 'error' }) })
    return () => controller.abort()
  }, [owner, request, query, attempt])

  const loadMore = () => {
    if (load.status !== 'ready' || !load.cursor || moreBusy) return
    const mine = generation.current
    setMoreBusy(true)
    setMoreFailed(false)
    readTravelTrips(request.current, owner, new AbortController().signal, load.cursor, { q: query })
      .then(page => {
        if (mine !== generation.current) return
        setLoad(old => old.status !== 'ready' ? old : {
          status: 'ready',
          trips: [...new Map([...old.trips, ...page.trips].map(trip => [trip.id, trip])).values()],
          cursor: page.nextCursor === old.cursor ? null : page.nextCursor,
        })
      })
      .catch(() => { if (mine === generation.current) setMoreFailed(true) })
      .finally(() => { if (mine === generation.current) setMoreBusy(false) })
  }

  const ready = load.status === 'ready' ? load : null
  const trips = ready ? arrange(ready.trips) : []
  const settling = input.trim() !== query
  const pageHasShared = trips.some(trip => trip.shared)
  const openJourney = (label: string) => routed ? <Link to={href} className={linkClass}>{label}</Link> : <a href={href} className={linkClass}>{label}</a>
  return (
    <section className={screen ? 'flex min-h-0 min-w-0 flex-1 flex-col' : 'flex min-w-0 flex-col gap-3 rounded-lg bg-muted p-3'} aria-label={t('feed.trip')}
      onKeyDown={screen ? event => { if (event.key === 'Escape') { event.stopPropagation(); onClear() } } : undefined}>
      {screen ? <header className="grid h-14 shrink-0 grid-cols-[40px_minmax(0,1fr)_40px] items-center gap-2 border-b border-border px-3">
        <button type="button" className="grid size-10 place-items-center rounded-full border-0 bg-transparent text-foreground hover:bg-secondary focus-visible:ring-2 focus-visible:ring-ring rtl:rotate-180" aria-label={t('feed.tripBack')} onClick={onClear}><ArrowLeft size={20} aria-hidden="true" /></button>
        <h2 className="m-0 truncate text-center text-ui-section font-semibold text-foreground">{t('feed.tripPick')}</h2>
      </header> : <header className="flex items-center justify-between gap-2">
        <strong className="inline-flex items-center gap-1.5 text-sm text-foreground"><Luggage size={17} aria-hidden="true" />{t('feed.tripPick')}</strong>
        <button type="button" className="grid size-8 place-items-center rounded-lg border-0 bg-transparent text-muted-foreground hover:bg-secondary hover:text-foreground disabled:opacity-50" disabled={disabled} aria-label={t('feed.tripClear')} onClick={onClear}><X size={17} aria-hidden="true" /></button>
      </header>}
      <div className={screen ? 'flex min-h-0 flex-1 flex-col gap-3 p-3' : 'contents'}>
      {(screen || searchOpen || input) && <label className="relative block">
        <Search size={15} aria-hidden="true" className="pointer-events-none absolute start-3 top-1/2 -translate-y-1/2 text-muted-foreground" />
        <input ref={searchRef} type="search" className={fieldClass + ' ps-9'} value={input} disabled={disabled} placeholder={t('feed.tripSearch')} aria-label={t('feed.tripSearch')} onChange={event => setInput(event.target.value)} />
      </label>}
      {load.status === 'loading' && <p role="status" className="m-0 text-xs text-muted-foreground">{t('common.loading')}</p>}
      {load.status === 'error' && <p role="alert" className="m-0 flex items-center gap-2 text-xs text-muted-foreground">{t('feed.tripLoadFailed')}
        <button type="button" className={textButton} onClick={() => { setLoad({ status: 'loading' }); setAttempt(count => count + 1) }}>{t('common.retry')}</button></p>}
      {ready && !trips.length && <p className="m-0 flex flex-wrap items-center gap-x-2 text-xs text-muted-foreground">{t(query ? 'feed.tripNoMatch' : 'feed.tripEmpty')}{!query && openJourney(t('feed.tripCreate'))}</p>}
      {ready && trips.length > 0 && !pageHasShared && !ready.cursor && !query && <p className="m-0 flex flex-wrap items-center gap-x-2 text-xs text-muted-foreground">{t('feed.tripNoneShared')}{openJourney(t('feed.tripCreate'))}</p>}
      {ready && trips.length > 0 && <ul className={'m-0 flex list-none flex-col gap-1 overflow-y-auto overscroll-y-contain p-0 transition-opacity ' + (screen ? 'min-h-0 flex-1 ' : 'max-h-52 ') + (settling ? 'opacity-60' : '')}>
        {trips.map(trip => {
          const line = serializeTrip(trip)
          return <li key={trip.id}>
            <button type="button" disabled={disabled || !line || !trip.shared} aria-pressed={value === line}
              className="flex w-full min-w-0 flex-col items-start gap-0.5 rounded-lg border-0 bg-card px-3 py-2 text-start text-sm text-foreground hover:bg-secondary aria-pressed:bg-secondary aria-pressed:text-primary disabled:opacity-50"
              onClick={() => onChange(value === line ? '' : line)}>
              <span className="min-w-0 max-w-full truncate font-medium">{trip.title}</span>
              <span className="min-w-0 max-w-full truncate text-xs text-muted-foreground">{[trip.destination, formatTripDates(trip, locale)].filter(Boolean).join(' · ')}</span>
              {!trip.shared && <span className="text-xs text-warning">{t('feed.tripPrivate')}</span>}
            </button>
          </li>
        })}
        {ready.cursor && <li className="flex items-center justify-center gap-2 py-1">
          {moreFailed && <span role="alert" className="text-xs text-muted-foreground">{t('feed.tripLoadFailed')}</span>}
          <button type="button" className={textButton} disabled={moreBusy || disabled} onClick={loadMore}>{moreBusy ? t('common.loading') : t(moreFailed ? 'common.retry' : 'feed.tripMore')}</button>
        </li>}
      </ul>}
      </div>
    </section>
  )
}
