import { useEffect, useRef, useState, type ReactNode } from 'react'
import { ChevronLeft, ChevronRight, Compass, MapPin } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { useUiTranslation, useUiLocale, formatUiNumber } from '@/shared/i18n/locale'
import { cn } from '@/shared/lib/utils'
import type { Post } from '../../feed'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import { checkInEntries } from '../utils/travelEntries'
import TravelCover from './TravelCover'
import { JourneyHeroSkeleton, JourneyLoading } from './JourneyLoading'

export type Footprint = { id: string; label: string; count: number; url?: string; posts: Post[] }

// One card per recorded location label, one visit per unique check-in post.
export function groupFootprints(posts: Post[]): Footprint[] {
  const groups = new Map<string, Footprint>()
  const seen = new Set<number>()
  const entries = checkInEntries(posts).sort((a, b) => b.date.localeCompare(a.date))
  for (const entry of entries) {
    if (seen.has(entry.post.id)) continue
    const label = entry.label.trim()
    if (!label) continue
    seen.add(entry.post.id)
    const id = label.normalize('NFC').toLowerCase().replace(/\s+/g, ' ')
    const group = groups.get(id) ?? { id, label, count: 0, posts: [] }
    group.count++
    group.posts.push(entry.post)
    group.url ??= entry.media.find(item => item.kind === 'image')?.url
    groups.set(id, group)
  }
  return [...groups.values()]
}

type Props = {
  places: Footprint[]
  passport: TravelPassportState
  mapAction: ReactNode
  localCount: number
  posts: Post[]
  more: boolean
  busy: boolean
  error: string
  journalCount: number | null
  go: (tab: 'places' | 'trips' | 'memories' | 'timeline', place?: string) => void
}
export default function JourneyOverview({ places, passport, mapAction, localCount, posts, more, busy, error, journalCount, go }: Props) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const [index, setIndex] = useState(0)
  const [broken, setBroken] = useState('')
  const size = places.length
  const pos = index % Math.max(1, size)
  const slide = places[pos]
  const data = passport.data
  const country = data?.geographyStatus === 'ready' && data.countries?.length === 1 && /^[A-Z]{2}$/.test(data.countries[0].code)
    ? new Intl.DisplayNames([locale], { type: 'region' }).of(data.countries[0].code)
    : undefined
  const stats = [
    [data?.countriesCount, 'profile.previewCountries', 'places'],
    [data?.tripsCount, 'profile.travelTrips', 'trips'],
    [(busy || error) && !posts.length && !localCount ? null : checkInEntries(posts).reduce((sum, item) => sum + item.media.length, localCount), 'profile.travelMemories', 'memories'],
    [journalCount, 'profile.travelJournal', 'timeline'],
  ] as const
  if (busy && !slide) return <JourneyLoading><JourneyHeroSkeleton/></JourneyLoading>
  const control = 'size-10 rounded-full border border-solid border-white/35 bg-black/30 text-white backdrop-blur-md hover:bg-black/50 hover:text-white'
  return (
    <section className="flex min-w-0 flex-col overflow-hidden rounded-ui-xl border border-solid border-border-subtle bg-card">
      <div className="relative isolate flex min-h-64 flex-1 flex-col justify-between overflow-hidden bg-muted p-5 text-white sm:min-h-[386px] sm:p-6">
        {slide?.url && broken !== slide.url
          ? <img src={slide.url} alt="" decoding="async" className="absolute inset-0 -z-20 size-full object-cover" onError={() => setBroken(slide.url ?? '')}/>
          : <TravelCover destination={slide?.label} className="absolute inset-0 -z-20 size-full"/>}
        <div className="absolute inset-0 -z-10 bg-linear-to-t from-slate-950/85 via-transparent to-slate-950/25"/>
        <div className="flex items-center justify-between gap-3">
          <strong className="flex items-center gap-2 text-ui-section drop-shadow-md"><Compass size={19}/>{t('profile.previewMyFootprints')}</strong>
          {mapAction}
        </div>
        {slide ? <div>
          <div className="flex items-end justify-between gap-3">
            <div className="grid min-w-0 gap-2">
              <h2 className="m-0 wrap-anywhere text-3xl font-bold text-white sm:text-[40px]">{slide.label}</h2>
              <button type="button" className="flex cursor-pointer flex-wrap items-center gap-1 border-0 bg-transparent p-0 text-start text-sm text-white drop-shadow-md hover:underline"
                onClick={() => go('places', slide.id)}>
                <MapPin size={16}/>{country && <span>{country} · </span>}<span>{formatUiNumber(slide.count,locale)}{more ? '+' : ''} {t('profile.previewCheckIns')}</span><ChevronRight size={15}/>
              </button>
            </div>
            {size > 1 && <div className="flex shrink-0 items-center gap-2">
              <Button size="icon" className={control} aria-label={t('profile.travelPreviousPlaces')} onClick={() => setIndex((pos + size - 1) % size)}><ChevronLeft/></Button>
              <Button size="icon" className={control} aria-label={t('profile.travelNextPlaces')} onClick={() => setIndex((pos + 1) % size)}><ChevronRight/></Button>
            </div>}
          </div>
          <div className="mt-4 flex max-w-56 gap-1">
            {places.map((place,i) => <button type="button" key={place.id} aria-label={place.label} aria-current={i === pos ? 'true' : undefined} onClick={() => setIndex(i)} className="flex h-5 min-w-0 flex-1 cursor-pointer items-center border-0 bg-transparent p-0"><span className={cn('h-1 w-full rounded-full', i === pos ? 'bg-white' : 'bg-white/35')}/></button>)}
          </div>
        </div> : <p className="m-0 text-ui-label">{t(busy ? 'common.loading' : 'profile.travelEmpty')}</p>}
      </div>
      <div className="grid grid-cols-2 items-center gap-y-3 py-4 @min-[550px]:grid-cols-4">
        {stats.map(([value, label, tab],i) => <button type="button" key={label} onClick={() => go(tab)} className={cn('grid min-w-0 cursor-pointer gap-1 border-0 bg-transparent px-5 text-start text-foreground hover:text-primary', i % 2 === 1 && 'border-s border-solid border-border-subtle', i === 2 && '@min-[550px]:border-s @min-[550px]:border-solid @min-[550px]:border-border-subtle')}>
          <strong className="text-2xl tabular-nums">{value == null ? '—' : formatUiNumber(value,locale)}{tab === 'memories' && more && value != null ? '+' : ''}</strong>
          <span className="text-sm text-muted-foreground">{t(label)}</span>
        </button>)}
      </div>
    </section>
  )
}

export function FootprintPlaces({ places, target, onOpen, more }: { places: Footprint[]; target: string | null; onOpen: (post: Post) => void; more: boolean }) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const rail = useRef<HTMLDivElement>(null)
  const selected = useRef<HTMLButtonElement>(null)
  useEffect(() => {
    if (!target || !selected.current) return
    selected.current.scrollIntoView({ block: 'nearest', inline: 'center', behavior: 'instant' })
    selected.current.focus({ preventScroll: true })
  }, [target, places.some(place => place.id === target)])
  if (!places.length) return null
  return <section className="grid min-w-0 gap-3">
    <div className="flex items-center justify-between">
      <h3 className="m-0 text-ui-section font-bold">{t('profile.previewMyFootprints')}</h3>
      <div className="flex gap-1">
        {[-1,1].map(direction => <Button key={direction} variant="ghost" size="icon" aria-label={t(direction < 0 ? 'profile.travelPreviousPlaces' : 'profile.travelNextPlaces')} onClick={() => rail.current?.scrollBy({ left: direction * ((rail.current.firstElementChild?.clientWidth ?? 250) + 12), behavior: 'smooth' })}>{direction < 0 ? <ChevronLeft/> : <ChevronRight/>}</Button>)}
      </div>
    </div>
    <div ref={rail} className="grid min-w-0 snap-x snap-mandatory auto-cols-[85%] grid-flow-col gap-3 overflow-x-auto pb-3 @min-[540px]:auto-cols-[calc(50%-6px)] @min-[880px]:auto-cols-[calc((100%-24px)/3)]">
      {places.map(place => <button type="button" key={place.id} ref={target === place.id ? selected : undefined} aria-current={target === place.id ? 'location' : undefined} onClick={() => onOpen(place.posts[0])} className={cn('min-w-0 snap-start cursor-pointer overflow-hidden rounded-ui-xl border border-solid bg-card p-0 text-start text-foreground', target === place.id ? 'border-primary ring-2 ring-inset ring-primary' : 'border-border-subtle')}>
        <div className="relative isolate flex min-h-60 items-end p-4 text-white">
          <TravelCover src={place.url} destination={place.label} className="absolute inset-0 -z-20 size-full"/>
          <div className="absolute inset-0 -z-10 bg-linear-to-t from-black/80 to-transparent"/>
          <strong className="text-xl font-bold">{place.label}</strong>
        </div>
        <div className="flex items-center justify-between gap-2 p-4 text-sm"><span>{formatUiNumber(place.count,locale)}{more ? '+' : ''} {t('profile.previewCheckIns')}</span><ChevronRight size={16}/></div>
      </button>)}
    </div>
  </section>
}
