import { useState } from 'react'
import { ChevronLeft, ChevronRight, Globe2, Play, Share2 } from 'lucide-react'
import { formatUiDate, formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogDescription, DialogTitle } from '@/shared/ui/dialog'
import { cn } from '@/shared/lib/utils'
import TravelCover from './TravelCover'
import { TravelPhotoOpener } from './TravelMediaViewer'
import { tripDays, type YearLeg } from '../utils/travelYear'
import type { Post } from '../../feed'

export type YearStamp = { code: string; label: string; date: string; world: boolean }
export type YearStat = { label: string; value: number | null }
type Props = {
  year: string
  legs: YearLeg[]
  stamps: YearStamp[]
  stats: YearStat[]
  onOpen: (post: Post) => void
  onTrips: () => void
  onPlaces: () => void
  onShare?: () => void
}

const PAGE = 4
const tones = ['text-primary', 'text-success', 'text-warning', 'text-info']

function Stats({ stats, className }: { stats: YearStat[]; className?: string }) {
  const locale = useUiLocale()
  return (
    <div className={cn('flex flex-wrap gap-x-6 gap-y-2', className)}>
      {stats.filter(s => s.value).map(s => (
        <span key={s.label} className="grid">
          <strong className="text-2xl font-bold tabular-nums">{formatUiNumber(s.value!, locale)}</strong>
          <span className="text-ui-caption">{s.label}</span>
        </span>
      ))}
    </div>
  )
}

function useRange() {
  const locale = useUiLocale()
  const short = (value: string) => formatUiDate(value, locale, { dateStyle: 'medium', ...(value.length === 10 ? { timeZone: 'UTC' } : {}) })
  return (start: string, end: string) => short(start) === short(end) ? short(start) : short(start) + ' – ' + short(end)
}

function Stamps({ stamps }: { stamps: YearStamp[] }) {
  const t = useUiTranslation(), locale = useUiLocale()
  return (
    <ul className="m-0 flex list-none flex-wrap justify-center gap-4 p-0">
      {stamps.map((stamp, i) => (
        <li key={(stamp.world ? 'w' : 'p') + stamp.code} className={cn(
          'grid size-28 content-center justify-items-center gap-1 border-4 border-double border-current bg-card p-2 text-center',
          stamp.world ? 'rounded-ui-xl' : 'rounded-full', tones[i % tones.length], i % 2 ? 'rotate-3' : '-rotate-3')}>
          <Globe2 size={18} aria-hidden="true" />
          <strong className="line-clamp-2 text-ui-label wrap-anywhere">{stamp.label}</strong>
          <time className="text-ui-caption text-muted-foreground" dateTime={stamp.date}>{formatUiDate(stamp.date, locale, { dateStyle: 'short', timeZone: 'UTC' })}</time>
          <span className="rounded-full border border-current px-2 text-ui-caption">{t('profile.yearFirstTime')}</span>
        </li>
      ))}
    </ul>
  )
}

function Story({ year, legs, stamps, stats, onClose, onShare }: Pick<Props, 'year' | 'legs' | 'stamps' | 'stats' | 'onShare'> & { onClose: () => void }) {
  const t = useUiTranslation(), range = useRange()
  const [position, setPosition] = useState(0)
  const slides = [
    { key: 'numbers', photo: legs.find(l => l.photos.length)?.photos[0]?.url, body: <><strong className="text-6xl font-bold">{year}</strong><Stats stats={stats} className="justify-center" /></> },
    ...legs.slice(0, 6).map(leg => ({ key: leg.id, photo: leg.photos[0]?.url, body: <>
      <span className="text-ui-label">{range(leg.start, leg.end)}</span>
      <strong className="text-4xl font-bold wrap-anywhere">{leg.title}</strong>
      {leg.quote && <q className="line-clamp-4 text-ui-section">{leg.quote}</q>}
    </> })),
    ...(stamps.length ? [{ key: 'stamps', photo: undefined, body: <><strong className="text-3xl font-bold">{t('profile.yearYourStamps')}</strong><div className="rounded-ui-xl bg-card p-4"><Stamps stamps={stamps.slice(0, 9)} /></div></> }] : []),
    { key: 'end', photo: [...legs].reverse().find(l => l.photos.length)?.photos[0]?.url, body: <>
      <strong className="text-3xl font-bold">{t('profile.yearEnd')}</strong>
      {onShare && <Button onClick={onShare}><Share2 />{t('profile.previewShare')}</Button>}
    </> },
  ]
  const index = Math.min(position, slides.length - 1), slide = slides[index]
  const move = (step: number) => setPosition(Math.max(0, Math.min(slides.length - 1, index + step)))
  return (
    <Dialog open onOpenChange={open => { if (!open) onClose() }}>
      <DialogContent className="h-[calc(100dvh-2rem)] max-w-md grid-rows-[auto_1fr_auto] overflow-hidden bg-neutral-900 text-white"
        onKeyDown={e => { if (e.key === 'ArrowRight') move(1); if (e.key === 'ArrowLeft') move(-1) }}>
        <div>
          <DialogTitle className="text-white">{t('profile.travelYear')} · {year}</DialogTitle>
          <DialogDescription className="sr-only">{t('profile.yearReplay')}</DialogDescription>
          <div className="mt-3 flex gap-1" aria-hidden="true">
            {slides.map((s, i) => <span key={s.key} className={cn('h-1 flex-1 rounded-full', i <= index ? 'bg-white' : 'bg-white/30')} />)}
          </div>
        </div>
        <div className="relative isolate flex min-h-0 flex-col items-center justify-center gap-4 overflow-y-auto rounded-ui-lg p-4 text-center" aria-live="polite">
          {slide.photo && <><img src={slide.photo} alt="" className="absolute inset-0 -z-20 size-full object-cover" /><div className="absolute inset-0 -z-10 bg-black/55" /></>}
          {slide.body}
        </div>
        <div className="flex items-center justify-between">
          <Button variant="secondary" size="icon" disabled={!index} aria-label={t('profile.travelPreviousPlaces')} onClick={() => move(-1)}><ChevronLeft /></Button>
          <span className="text-ui-caption tabular-nums">{index + 1} / {slides.length}</span>
          <Button variant="secondary" size="icon" disabled={index === slides.length - 1} aria-label={t('profile.travelNextPlaces')} onClick={() => move(1)}><ChevronRight /></Button>
        </div>
      </DialogContent>
    </Dialog>
  )
}

export default function JourneyYear({ year, legs, stamps, stats, onOpen, onTrips, onPlaces, onShare }: Props) {
  const t = useUiTranslation(), locale = useUiLocale(), range = useRange()
  const [all, setAll] = useState(false)
  const [story, setStory] = useState(false)
  const cover = legs.find(l => l.photos.length)?.photos[0]?.url
  const longest = legs.filter(l => l.trip).sort((a, b) => tripDays(b.start, b.end) - tripDays(a.start, a.end))[0]
  const richest = [...legs].sort((a, b) => b.photos.length - a.photos.length)[0]
  const highlights = legs.length > 2 ? [
    longest && { label: t('profile.yearLongest'), leg: longest },
    richest?.photos.length ? { label: t('profile.yearMostPhotos'), leg: richest } : undefined,
    { label: t('profile.yearFirstLeg'), leg: legs[0] },
  ].filter(v => !!v).filter((v, i, list) => list.findIndex(other => other.leg.id === v.leg.id) === i) : []
  return (
    <>
      <div className="relative isolate flex min-h-80 flex-col justify-between gap-4 overflow-hidden rounded-ui-xl p-4 text-white sm:p-6">
        {cover ? <img src={cover} alt="" className="absolute inset-0 -z-20 size-full object-cover" /> : <TravelCover className="absolute inset-0 -z-20 size-full" />}
        <div className="absolute inset-0 -z-10 bg-linear-to-t from-black/80 to-black/10" />
        <Button variant="secondary" className="self-start rounded-full" disabled={!year} onClick={() => setStory(true)}><Play />{t('profile.yearReplay')}</Button>
        <div className="flex flex-wrap items-end justify-between gap-3">
          <strong className="text-6xl font-bold">{year}</strong>
          <Stats stats={stats} className="rounded-ui-lg bg-black/45 px-4 py-3" />
        </div>
      </div>
      {legs.length > 0 && (
        <section className="grid min-w-0 gap-3">
          <h3 className="m-0 text-ui-section font-semibold">{t('profile.yearLegs')}</h3>
          <ol className={cn('m-0 grid list-none gap-4 p-0', legs.length > 1 && 'border-0 border-s-2 border-dashed border-primary/30 ps-4')}>
            {(all ? legs : legs.slice(0, PAGE)).map((leg, i) => (
              <li key={leg.id} className={cn('flex min-w-0 flex-col gap-3 rounded-ui-xl border border-solid border-border-subtle bg-card p-2',
                legs.length > 1 && (i % 2 ? '@2xl:flex-row-reverse' : '@2xl:flex-row'))}>
                <div className={cn('relative shrink-0 overflow-hidden rounded-ui-lg', legs.length > 1 ? 'h-48 @2xl:w-[44%]' : 'h-72')}>
                  <TravelCover destination={leg.place || leg.title} src={leg.photos[0]?.url} className="size-full" />
                  <TravelPhotoOpener items={leg.photos} icon={false} className="absolute inset-0 size-full" />
                </div>
                <div className="flex min-w-0 flex-1 flex-col items-start justify-center gap-1 px-2 pb-2">
                  <span className="text-ui-caption text-muted-foreground">{range(leg.start, leg.end)}</span>
                  <Button variant="ghost" className="h-auto max-w-full justify-start p-0 text-start text-ui-section font-bold whitespace-normal"
                    onClick={() => leg.trip ? onTrips() : leg.post ? onOpen(leg.post) : onPlaces()}><strong>{leg.title}</strong></Button>
                  {leg.place !== leg.title && <span className="text-ui-caption text-muted-foreground wrap-anywhere">{leg.place}</span>}
                  {leg.quote && <q className="line-clamp-2 text-ui-body italic wrap-anywhere">{leg.quote}</q>}
                  {leg.photos.length > 1 && (
                    <div className="mt-1 flex gap-1">
                      {leg.photos.slice(1, 4).map(photo => <TravelCover key={photo.url} src={photo.url} className="h-11 w-13 rounded-ui-sm" />)}
                    </div>
                  )}
                </div>
              </li>
            ))}
          </ol>
          {!all && legs.length > PAGE && <Button variant="outline" className="justify-self-center" onClick={() => setAll(true)}>{t('profile.yearShowAll', { count: formatUiNumber(legs.length, locale) })}</Button>}
        </section>
      )}
      {stamps.length > 0 && (
        <section className="grid min-w-0 gap-3">
          <div className="flex items-center justify-between gap-3">
            <h3 className="m-0 text-ui-section font-semibold">{t('profile.yearStamps')}</h3>
            <Button variant="ghost" className="text-primary" onClick={onPlaces}>{t('profile.travelViewAll')}<ChevronRight /></Button>
          </div>
          <div className="rounded-ui-xl border border-solid border-border-subtle bg-card p-5"><Stamps stamps={stamps} /></div>
        </section>
      )}
      {highlights.length > 0 && (
        <section className="grid min-w-0 gap-3">
          <h3 className="m-0 text-ui-section font-semibold">{t('profile.yearHighlights')}</h3>
          <div className="grid grid-cols-2 gap-3 @2xl:grid-cols-3">
            {highlights.map(item => (
              <div key={item.label} className="relative isolate flex min-h-44 flex-col justify-end overflow-hidden rounded-ui-xl p-3 text-white">
                <TravelCover dark destination={item.leg.place || item.leg.title} src={item.leg.photos[0]?.url} className="absolute inset-0 -z-20 size-full" />
                <div className="absolute inset-0 -z-10 bg-linear-to-t from-black/75 to-transparent" />
                <span className="text-ui-caption">{item.label}</span>
                <strong className="line-clamp-2 text-ui-section wrap-anywhere">{item.leg.title}</strong>
              </div>
            ))}
          </div>
        </section>
      )}
      {story && <Story year={year} legs={legs} stamps={stamps} stats={stats} onClose={() => setStory(false)} onShare={onShare && (() => { setStory(false); onShare() })} />}
    </>
  )
}
