import { type ReactNode, useEffect, useState } from 'react'
import { Compass, ChevronLeft, ChevronRight, Globe2, Images, MapPin, Pause, Play, Route, Share2, Copy } from 'lucide-react'
import { useUiTranslation, useUiLocale, formatUiNumber, formatUiDate } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogTitle, DialogDescription } from '@/shared/ui/dialog'
import type { Post } from '../../feed'
import { checkInEntries } from '../utils/travelEntries'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import TravelCover from './TravelCover'
import JourneyYear from './JourneyYear'
import { tripDays, yearLegs } from '../utils/travelYear'
import { TravelPhotoOpener, type TravelMedia } from './TravelMediaViewer'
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
type Slide = { label: string; date: string; url?: string; post?: Post; media?: TravelMedia }
function Reel({ slides, onOpen }: { slides: Slide[]; onOpen: (p: Post) => void }) {
  const t = useUiTranslation(),
    locale = useUiLocale()
  const [pos, setPos] = useState(0)
  const [playing, setPlaying] = useState(false)
  const [broken, setBroken] = useState('')
  const size = slides.length
  const index = pos % Math.max(1, size),
    slide = slides[index]
  const firstDot = Math.max(0, Math.min(index - 3, size - 7))
  const reelPhotos = slides.flatMap(item => item.media ? [item.media] : [])
  const photoIndex = slide?.media ? reelPhotos.indexOf(slide.media) : -1
  useEffect(() => {
    if (!playing || size < 2) return
    const id = window.setInterval(() => {
      if (!document.hidden) setPos((p) => (p + 1) % size)
    }, 5000)
    return () => window.clearInterval(id)
  }, [playing, size])
  if (!slide)
    return (
      <div className="relative isolate flex min-h-72 flex-1 items-end overflow-hidden rounded-ui-xl bg-muted p-5 sm:min-h-[345px]">
        <TravelCover className="absolute inset-0 -z-10 size-full" />
        <p className="m-0 rounded-ui-md bg-card p-3 text-ui-label">{t('profile.travelEmpty')}</p>
      </div>
    )
  return (
    <div className={'relative isolate flex min-h-72 flex-1 flex-col justify-end overflow-hidden rounded-ui-xl bg-muted p-4 text-white sm:min-h-[345px] sm:p-6'}>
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
      <div className="absolute inset-0 -z-10 bg-linear-to-t from-black/80 via-transparent to-black/35" />
      {photoIndex >= 0 && broken !== slide.url && <TravelPhotoOpener items={reelPhotos} initialIndex={photoIndex} onOpen={() => setPlaying(false)} icon={false} className="absolute inset-0 z-0 size-full" />}
      <strong className="absolute start-5 end-36 top-6 flex items-center gap-2 text-ui-section">
        <Compass className="shrink-0" />{t('profile.footprint')}
      </strong>
      <div className="pointer-events-none relative z-10 flex flex-wrap items-end justify-between gap-3 [&_button]:pointer-events-auto">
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
          {size > 1 && (
            <div className="mt-2 flex items-center">
              {slides.slice(firstDot, firstDot + 7).map((item, offset) => {
                const target = firstDot + offset
                return (
                  <button key={target} type="button" aria-current={target === index}
                    aria-label={item.label + ' ' + formatUiNumber(target + 1, locale)}
                    className="grid h-7 w-7 cursor-pointer place-items-center border-0 bg-transparent p-0"
                    onClick={() => setPos(target)}>
                    <span className={target === index ? 'h-2 w-6 rounded-full bg-white' : 'size-2 rounded-full bg-white/60'} />
                  </button>
                )
              })}
            </div>
          )}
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

    </div>
  )
}
type Props = {
  photosFor?: (destination:string,start:string,end:string)=>TravelMedia[]
  localCount?:number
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
  photosFor,
  mapAction,
  passport,
  posts,
  onOpen,
  localCount = 0,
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
      .map((a) => ({ label: e.label, date: e.date, url: a.url!, post: e.post, media: { ...a, url: a.url!, location: e.label, date: e.date } })),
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
      'profile.visitedCountries',
      data?.countriesCount,
      'places',
    ],
    [
      MapPin,
      'profile.visitedProvinces',
      data?.provincesVisited,
      'places',
    ],
    [
      Route,
      'profile.travelTrips',
      data?.tripsCount,
      'trips',
    ],
    [
      Images,
      'profile.travelMemories',
      error || busy ? null : visible.reduce((n, e) => n + e.media.length, localCount),
      'memories',
    ],
  ] as const
  const checkinCount = annualData?.status === 'ready' ? serverYear?.checkinsCount ?? 0 : null
  // Share only aggregate counts after explicit preview and confirmation.
  // Never include account identifiers, private notes, photos or location details.
  const figures: [string, number | null | undefined][] = annualData?.status === 'ready' ? [
    [t('profile.travelTrips'), serverYear?.tripsCount ?? 0],
    [t('profile.travelMemories'), serverYear?.memoriesCount ?? 0],
    [t('profile.previewCheckIns'), checkinCount],
  ] : []
  const summary = [t('profile.travelYear') + ' ' + year,
    ...(data?.geographyStatus === 'ready' ? [t('profile.yearNewPlaces') + ': ' + formatUiNumber(visits.length, locale)] : []),
    ...figures.filter(([, value]) => value != null).map(([label, value]) => label + ': ' + formatUiNumber(value!, locale)),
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
  if (annual) {
    const legs = yearLegs(year, routes, entries, photosFor ?? (() => []))
    const complete = !!tripPages && !tripPages.cursor && !tripPages.busy && !tripPages.error
    const ready = annualData?.status === 'ready'
    const yearStats = [
      { label: t('profile.yearNewPlaces'), value: data?.geographyStatus === 'ready' ? visits.length : null },
      { label: t('profile.travelTrips'), value: ready ? serverYear?.tripsCount ?? 0 : null },
      { label: t('profile.yearDays'), value: complete ? routes.reduce((n, trip) => n + tripDays(trip.startDate, trip.endDate), 0) : null },
      { label: t('profile.travelMemories'), value: ready ? serverYear?.memoriesCount ?? 0 : null },
      { label: t('profile.travelCheckIn'), value: checkinCount },
    ]
    return (
      <div className="flex min-w-0 flex-col gap-5">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div className="grid min-w-0 gap-1">
            <h2 className="sr-only">{t('profile.travelYear')}</h2>
            <span className="text-ui-caption text-muted-foreground">{t('profile.travelYearHint')}</span>
          </div>
          <div className="flex flex-wrap items-center gap-2">
          {years.length > 0 && (
            <div role="group" aria-label={t('profile.travelChoose')} className="flex flex-wrap gap-2">
              {years.map((y) => (
                <Button key={y} size="lg" variant={y === year ? 'default' : 'outline'} aria-pressed={y === year} onClick={() => setSelected(y)}>{y}</Button>
              ))}
            </div>
          )}
          <Button size="lg" variant="outline" disabled={!canShare} onClick={() => { setCopyStatus('idle'); setShareOpen(true) }}><Share2/>{t('profile.previewShare')}</Button>
          </div>
        </div>
      <Dialog open={shareOpen && canShare} onOpenChange={setShareOpen}>
        <DialogContent>
          <DialogTitle>{t('profile.previewShare')} · {t('profile.travelYear')}</DialogTitle>
          <DialogDescription>{t('common.preview')}</DialogDescription>
          <textarea readOnly aria-label={t('profile.travelYear')} value={summary} className="min-h-48 w-full rounded-ui-md border border-border-subtle bg-background p-3 text-ui-body text-foreground"/>
          <Button onClick={() => void copyRecap()}><Copy/>{t('profile.previewCopyRecap')}</Button>
          {copyStatus === 'done' && <p role="status" className="m-0 text-success">{t('common.success')}</p>}
          {copyStatus === 'error' && <p role="alert" className="m-0 text-destructive">{t('profile.tripWriteFailed')}</p>}
        </DialogContent>
      </Dialog>
        {year ? <JourneyYear key={year} year={year} legs={legs} stats={yearStats}
          stamps={visits.map(v => ({ code: v.code, label: v.label, date: v.firstVisitedAt, world: v.world }))}
          onOpen={onOpen} onTrips={() => go('trips')} onPlaces={() => go('places')}
          onShare={canShare ? () => { setCopyStatus('idle'); setShareOpen(true) } : undefined} />
          : !busy && !error && !tripPages?.busy && !tripPages?.error && annualData?.status !== 'loading' && annualData?.status !== 'error' &&
            <p className="m-0 rounded-ui-xl border border-solid border-border-subtle bg-card p-6 text-center text-ui-label text-muted-foreground">{t('profile.travelEmpty')}</p>}
      {annualData?.status === 'error' && <Button variant="outline" onClick={annualData.retry}>{t('common.retry')}</Button>}
      {annualData?.status === 'loading' && <p role="status">{t('common.loading')}</p>}
      {tripPages && (tripPages.busy || tripPages.error || tripPages.cursor) && (
        <Button disabled={tripPages.busy} variant="outline" onClick={tripPages.error && !tripPages.cursor ? tripPages.retry : () => void tripPages.more()}>
          {t(tripPages.busy ? 'common.loading' : tripPages.error ? 'common.retry' : 'profile.loadMoreTrips')}
        </Button>
      )}
      {(error || more) && (
        <Button disabled={busy} variant="outline" onClick={error ? onRetry : onMore}>
          {t(error ? 'common.retry' : 'profile.loadOlderPosts')}
        </Button>
      )}
      </div>
    )
  }
  return (
    <div className="flex min-w-0 flex-col overflow-hidden rounded-ui-xl border border-solid border-border-subtle bg-card">
      <div className="relative flex flex-1 flex-col [&>div:first-child]:rounded-b-none">
        <Reel key={year} slides={photos.length ? photos : fallback} onOpen={onOpen} />
        {mapAction && <div className="absolute end-4 top-4">{mapAction}</div>}
      </div>
      <div className="grid grid-cols-2 gap-y-3 px-1.5 py-4 @min-[550px]:grid-cols-4">
        {stats.map(([Icon, label, value, tab]) => (
          <button
            type="button"
            key={label}
            className="min-w-0 cursor-pointer border-0 border-solid border-border-subtle bg-card px-3 text-start text-foreground even:border-s hover:bg-accent @min-[550px]:not-first:border-s"
            onClick={() => go(tab)}
          >
            <span className="min-w-0">
              <strong className="block text-2xl font-bold tracking-tight tabular-nums">
                {value == null ? '—' : formatUiNumber(value, locale)}
                {Icon === MapPin && data?.provincesTotal != null && (
                  <span className="text-ui-caption text-muted-foreground">
                    {' '}
                    / {formatUiNumber(data.provincesTotal, locale)}
                  </span>
                )}
                {tab === 'memories' && more && value != null ? ' +' : ''}
              </strong>
              <span className="block wrap-anywhere text-ui-caption text-muted-foreground">{t(label)}</span>
            </span>
          </button>
        ))}
      </div>
    </div>
  )
}
