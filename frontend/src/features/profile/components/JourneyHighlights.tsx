import { type ReactNode, useEffect, useState } from 'react'
import { CalendarDays, MapPinned, ChevronLeft, ChevronRight, Globe2, Images, MapPin, Pause, Play, Route, Share2, Copy } from 'lucide-react'
import { useUiTranslation, useUiLocale, formatUiNumber, formatUiDate } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogTitle, DialogDescription } from '@/shared/ui/dialog'
import type { Post } from '../../feed'
import { checkInEntries } from '../utils/travelEntries'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import TravelCover from './TravelCover'
import type { useTravelTripPages } from '../hooks/useTravelTripPages'

export function journeyEvents(passport: TravelPassportState, locale: string) {
  const names = new Map(passport.catalog?.provinces.map((p) => [p.code, p.name]))
  const regions = new Intl.DisplayNames([locale], { type: 'region' })
  return [
    ...(passport.data?.provinces ?? []).map((v) => ({ ...v, world: false, label: names.get(v.code) ?? v.code })),
    ...(passport.data?.countries ?? []).map((v) => ({
      ...v,
      world: true,
      label: /^[A-Z]{2}$/.test(v.code) ? (regions.of(v.code) ?? v.code) : v.code,
    })),
  ]
}
type Slide = { label: string; date: string; url?: string; post?: Post }
function Reel({ slides, onOpen, annual }: { slides: Slide[]; onOpen: (p: Post) => void; annual: boolean }) {
  const t = useUiTranslation(),
    locale = useUiLocale()
  const [pos, setPos] = useState(0)
  const [playing, setPlaying] = useState(
    () => annual && !(typeof matchMedia === 'function' && matchMedia('(prefers-reduced-motion: reduce)').matches),
  )
  const [broken, setBroken] = useState('')
  const size = slides.length
  const index = pos % Math.max(1, size),
    slide = slides[index]
  useEffect(() => {
    if (!playing || size < 2) return
    const id = window.setInterval(() => {
      if (!document.hidden) setPos((p) => (p + 1) % size)
    }, 5000)
    return () => window.clearInterval(id)
  }, [playing, size])
  if (!slide)
    return (
      <div className="relative isolate flex min-h-56 items-end overflow-hidden rounded-ui-xl bg-muted p-5">
        <TravelCover className="absolute inset-0 -z-10 size-full" />
        <p className="m-0 rounded-ui-md bg-card p-3 text-ui-label">{t('profile.travelEmpty')}</p>
      </div>
    )
  return (
    <div className="relative isolate flex min-h-72 flex-1 flex-col justify-end overflow-hidden rounded-ui-xl bg-muted p-4 text-white sm:min-h-86.25 sm:p-6">
      {slide.url && broken !== slide.url ? (
        <img
          src={slide.url}
          alt=""
          decoding="async"
          className="absolute inset-0 -z-20 size-full object-cover"
          onError={() => setBroken(slide.url ?? '')}
        />
      ) : (
        <TravelCover destination={slide.label} className="absolute inset-0 -z-20 size-full" />
      )}
      <div className="absolute inset-0 -z-10 bg-linear-to-t from-black/85 via-black/20 to-transparent" />
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div className="min-w-0">
          <div className="flex items-center gap-2 text-ui-label">
            <MapPin size={17} />
            {formatUiDate(slide.date, locale, { dateStyle: 'long', timeZone: 'UTC' })}
          </div>
          <h2 className="m-0 mt-1 line-clamp-2 wrap-anywhere text-3xl font-bold text-white sm:text-4xl">
            {slide.post ? (
              <button
                type="button"
                className="cursor-pointer border-0 bg-transparent p-0 text-start font-inherit text-white hover:underline"
                onClick={() => onOpen(slide.post!)}
              >
                {slide.label}
              </button>
            ) : (
              slide.label
            )}
          </h2>
        </div>
        {size > 1 && (
          <div className="flex items-center gap-1 rounded-full bg-black/45 p-1 text-white">
            <Button
              className="text-white hover:bg-white/20 hover:text-white"
              variant="ghost"
              size="icon"
              aria-label={t('profile.travelPreviousPlaces')}
              onClick={() => setPos((index + size - 1) % size)}
            >
              <ChevronLeft />
            </Button>
            <Button
              className="text-white hover:bg-white/20 hover:text-white"
              variant="ghost"
              size="icon"
              aria-label={t(playing ? 'profile.travelPause' : 'profile.travelPlay')}
              onClick={() => setPlaying((p) => !p)}
            >
              {playing ? <Pause /> : <Play />}
            </Button>
            <Button
              className="text-white hover:bg-white/20 hover:text-white"
              variant="ghost"
              size="icon"
              aria-label={t('profile.travelNextPlaces')}
              onClick={() => setPos((index + 1) % size)}
            >
              <ChevronRight />
            </Button>
            <span className="px-2 text-ui-caption tabular-nums">
              {index + 1} / {size}
            </span>
          </div>
        )}
      </div>
      {size > 1 && (
        <progress
          aria-hidden="true"
          className="mt-4 h-1 w-full overflow-hidden rounded-full border-0 bg-white/30 [&::-webkit-progress-bar]:bg-transparent [&::-webkit-progress-value]:bg-white"
          max={size}
          value={index + 1}
        />
      )}
    </div>
  )
}
type Props = {
  mapAction?: ReactNode
  passport: TravelPassportState
  posts: Post[]
  onOpen: (post: Post) => void
  annual?: boolean
  annualData?: ReturnType<typeof import('../hooks/useTravelInsights').useTravelAnnual>
  tripPages?: ReturnType<typeof useTravelTripPages>
  more: boolean
  busy: boolean
  error: string
  onRetry: () => void
  onMore: () => void
  go: (tab: 'places' | 'trips' | 'memories') => void
}
export default function JourneyHighlights({
  mapAction,
  passport,
  posts,
  onOpen,
  annual = false,
  annualData,
  tripPages,
  more,
  busy,
  error,
  onRetry,
  onMore,
  go,
}: Props) {
  const t = useUiTranslation(),
    locale = useUiLocale(),
    data = passport.data
  const [selected, setSelected] = useState('')
  const [shareOpen, setShareOpen] = useState(false)
  const [copyStatus, setCopyStatus] = useState<'idle' | 'done' | 'error'>('idle')
  const entries = checkInEntries(posts)
  const events = journeyEvents(passport, locale)
  const trips = annual ? tripPages?.trips ?? [] : data?.trips ?? []
  const years = [
    ...new Set(
      [...entries.map((e) => e.date), ...events.map((v) => v.firstVisitedAt), ...trips.map((v) => v.startDate), ...(annualData?.years.map(v => String(v.year) + '-01-01') ?? [])]
        .filter((v) => Number.isFinite(Date.parse(v)))
        .map((v) => v.slice(0, 4)),
    ),
  ]
    .sort()
    .reverse()
  const year = annual ? (years.includes(selected) ? selected : (years[0] ?? '')) : ''
  const serverYear = annualData?.years.find(v => String(v.year) === year)
  const visible = entries.filter((e) => e.date.startsWith(year))
  const visits = events.filter((e) => e.firstVisitedAt.startsWith(year))
  const routes = trips.filter((e) => e.startDate.startsWith(year) && Number.isFinite(Date.parse(e.startDate)))
  const photos = visible.filter(e => Number.isFinite(Date.parse(e.date))).flatMap((e) =>
    e.media
      .filter((a) => a.kind === 'image')
      .map((a) => ({ label: e.label, date: e.date, url: a.url!, post: e.post })),
  )
  const fallback = [
    ...visits.map((v) => ({ date: v.firstVisitedAt, label: v.label })),
    ...routes.map((v) => ({ date: v.startDate, label: v.destination })),
    ...visible.map(({ date, label, post }) => ({ date, label, post })),
  ]
    .filter((s) => Number.isFinite(Date.parse(s.date)))
    .sort((a, b) => b.date.localeCompare(a.date))
  const stats = [
    [
      Globe2,
      annual ? 'profile.travelFirstCountries' : 'profile.visitedCountries',
      annual ? (data?.countries && data.geographyStatus === 'ready' ? visits.filter((v) => v.world).length : null) : data?.countriesCount,
      'places',
      'text-success bg-success/10',
    ],
    [
      MapPin,
      annual ? 'profile.travelFirstProvinces' : 'profile.visitedProvinces',
      annual ? (data?.provinces && data.geographyStatus === 'ready' ? visits.filter((v) => !v.world).length : null) : data?.provincesVisited,
      'places',
      'text-primary bg-accent',
    ],
    [
      Route,
      'profile.travelTrips',
      annual ? (annualData?.status === 'ready' ? serverYear?.tripsCount ?? 0 : null) : data?.tripsCount,
      'trips',
      'text-warning bg-warning/10',
    ],
    [
      Images,
      'profile.travelMemories',
      annual ? (annualData?.status === 'ready' ? serverYear?.memoriesCount ?? 0 : null) : error || busy ? null : visible.reduce((n, e) => n + e.media.length, 0),
      'memories',
      'text-info bg-info/10',
    ],
  ] as const
  const checkinCount = annualData?.status === 'ready' ? serverYear?.checkinsCount ?? 0 : null
  // Share only aggregate counts after explicit preview and confirmation.
  // Never include account identifiers, private notes, photos or location details.
  const summary = [t('profile.travelYear') + ' ' + year,
    ...stats.filter(([, , value]) => value != null).map(([, label, value]) => t(label) + ': ' + formatUiNumber(value!, locale)),
    ...(checkinCount == null ? [] : [t('profile.previewCheckIns') + ': ' + formatUiNumber(checkinCount, locale)]),
  ].join('\n')
  const canShare = annual && !!year && annualData?.status === 'ready'
  async function copyRecap() {
    try {
      await navigator.clipboard.writeText(summary)
      setCopyStatus('done')
    } catch {
      setCopyStatus('error')
    }
  }
  return (
    <div
      className={
        annual
          ? 'flex min-w-0 flex-col gap-3'
          : 'flex min-w-0 flex-col overflow-hidden rounded-ui-xl border border-solid border-border-subtle bg-card'
      }
    >
      {annual && (
        <div className="flex flex-wrap items-center justify-between gap-3 rounded-ui-xl border border-border-subtle bg-card p-4 sm:p-5">
          <div className="grid min-w-0 gap-2"><span className="flex items-center gap-2 text-ui-label font-medium text-primary"><CalendarDays size={18}/>{t('profile.travelYear')}</span>
            {year && <strong className="text-4xl font-bold tabular-nums text-foreground">{formatUiNumber(Number(year), locale, { useGrouping: false })}</strong>}
            <span className="text-ui-caption text-muted-foreground">{t('profile.travelYearHint')}</span></div>
          <div className="flex flex-wrap items-center gap-2">
          {years.length > 0 && (
            <select
              className="min-h-control-touch rounded-ui-md border border-solid border-border bg-card px-4 text-foreground"
              aria-label={t('profile.travelChoose')}
              value={year}
              onChange={(e) => setSelected(e.target.value)}
            >
              {years.map((y) => (
                <option key={y}>{y}</option>
              ))}
            </select>
          )}
          <Button variant="outline" disabled={!canShare} onClick={() => { setCopyStatus('idle'); setShareOpen(true) }}><Share2/>{t('profile.previewShare')}</Button>
          </div>
        </div>
      )}
      {annual && <Dialog open={shareOpen && canShare} onOpenChange={setShareOpen}>
        <DialogContent>
          <DialogTitle>{t('profile.previewShare')} · {t('profile.travelYear')}</DialogTitle>
          <DialogDescription>{t('common.preview')}</DialogDescription>
          <textarea readOnly aria-label={t('profile.travelYear')} value={summary} className="min-h-48 w-full rounded-ui-md border border-border-subtle bg-background p-3 text-ui-body text-foreground"/>
          <Button onClick={() => void copyRecap()}><Copy/>{t('profile.previewCopyRecap')}</Button>
          {copyStatus === 'done' && <p role="status" className="m-0 text-success">{t('common.success')}</p>}
          {copyStatus === 'error' && <p role="alert" className="m-0 text-destructive">{t('profile.tripWriteFailed')}</p>}
        </DialogContent>
      </Dialog>}
      <div className="relative flex flex-1 flex-col [&>div:first-child]:rounded-b-none">
        <Reel key={year} slides={photos.length ? photos : fallback} annual={annual} onOpen={onOpen} />
        {mapAction && <div className="absolute end-4 top-4">{mapAction}</div>}
      </div>
      <div className={annual ? "grid grid-cols-2 gap-2 rounded-ui-xl border border-border-subtle bg-card p-3 @journey-wide:grid-cols-4" : "grid grid-cols-2 gap-1 p-2 @journey-wide:grid-cols-4"}>
        {stats.map(([Icon, label, value, tab, tone]) => (
          <button
            type="button"
            key={label}
            className="flex min-w-0 cursor-pointer items-center justify-center gap-2 rounded-ui-lg border-0 bg-card p-2 text-start text-foreground hover:bg-accent"
            onClick={() => go(tab)}
          >
            <span className={'grid size-9 shrink-0 place-items-center rounded-ui-md ' + tone}>
              <Icon size={19} />
            </span>
            <span className="min-w-0">
              <strong className="block text-ui-section">
                {value == null ? '—' : formatUiNumber(value, locale)}
                {!annual && Icon === MapPin && data?.provincesTotal != null && (
                  <span className="text-ui-caption text-muted-foreground">
                    {' '}
                    / {formatUiNumber(data.provincesTotal, locale)}
                  </span>
                )}
                {!annual && tab === 'memories' && more && value != null ? ' +' : ''}
              </strong>
              <span className="block wrap-anywhere text-ui-caption text-muted-foreground">{t(label)}</span>
            </span>
          </button>
        ))}
      </div>
      {annual && (
        <section className="grid min-w-0 gap-3 rounded-ui-xl border border-border-subtle bg-card p-4">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div className="flex min-w-0 items-center gap-3"><span className="grid size-11 shrink-0 place-items-center rounded-ui-lg bg-accent text-primary"><MapPinned size={22}/></span><div className="grid min-w-0 gap-1"><strong className="text-ui-section">{checkinCount == null ? '—' : formatUiNumber(checkinCount, locale)}</strong><span className="text-ui-caption text-muted-foreground">{t('profile.travelCheckIn')}</span></div></div>
            <Button variant="outline" onClick={() => go('memories')}>{t('profile.travelViewAll')}</Button>
          </div>
          {routes.length > 0 && <h3 className="m-0 border-t border-border-subtle pt-3 text-ui-section font-semibold">{t('profile.travelTrips')}</h3>}
          <div className="grid gap-2 sm:grid-cols-2">
          {routes.map((trip) => (
            <Button
              key={trip.id}
              variant="outline"
              className="h-auto min-w-0 justify-start gap-3 p-3"
              onClick={() => go('trips')}
            >
              <CalendarDays />
              <span className="truncate">
                {trip.title} · {formatUiDate(trip.startDate, locale, { dateStyle: 'medium', timeZone: 'UTC' })}
              </span>
            </Button>
          ))}
          </div>
        </section>
      )}
      {annual && annualData?.status === 'error' && <Button variant="outline" onClick={annualData.retry}>{t('common.retry')}</Button>}
      {annual && annualData?.status === 'loading' && <p role="status">{t('common.loading')}</p>}
      {annual && tripPages && (tripPages.busy || tripPages.error || tripPages.cursor) && (
        <Button disabled={tripPages.busy} variant="outline" onClick={tripPages.error && !tripPages.cursor ? tripPages.retry : () => void tripPages.more()}>
          {t(tripPages.busy ? 'common.loading' : tripPages.error ? 'common.retry' : 'profile.loadMoreTrips')}
        </Button>
      )}
      {annual && (error || more) && (
        <Button disabled={busy} variant="outline" onClick={error ? onRetry : onMore}>
          {t(error ? 'common.retry' : 'profile.loadOlderPosts')}
        </Button>
      )}
    </div>
  )
}
