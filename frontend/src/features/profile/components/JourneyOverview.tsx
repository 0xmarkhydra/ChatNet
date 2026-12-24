import { useEffect, useRef } from 'react'
import { ChevronLeft, ChevronRight } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { useUiTranslation, useUiLocale, formatUiNumber } from '@/shared/i18n/locale'
import { cn } from '@/shared/lib/utils'
import type { Post } from '../../feed'
import { checkInEntries, splitPlaceLabel } from '../utils/travelEntries'
import TravelCover from './TravelCover'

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

export function FootprintPlaces({ places, target, onOpen, more }: { places: Footprint[]; target: string | null; onOpen: (post: Post) => void; more: boolean }) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const rail = useRef<HTMLDivElement>(null)
  const selected = useRef<HTMLButtonElement>(null)
  const hasTarget = places.some(place => place.id === target)
  useEffect(() => {
    if (!target || !hasTarget || !selected.current) return
    selected.current.scrollIntoView({ block: 'nearest', inline: 'center', behavior: 'instant' })
    selected.current.focus({ preventScroll: true })
  }, [target, hasTarget])
  if (!places.length) return null
  return <section className="grid min-w-0 gap-3">
    <div className="flex items-center justify-between">
      <h3 className="m-0 text-ui-section font-bold">{t('profile.previewMyFootprints')}</h3>
      <div className="flex gap-1">
        {[-1,1].map(direction => <Button key={direction} variant="ghost" size="icon" aria-label={t(direction < 0 ? 'profile.travelPreviousPlaces' : 'profile.travelNextPlaces')} onClick={() => rail.current?.scrollBy({ left: direction * ((rail.current.firstElementChild?.clientWidth ?? 250) + 12), behavior: 'smooth' })}>{direction < 0 ? <ChevronLeft/> : <ChevronRight/>}</Button>)}
      </div>
    </div>
    <div ref={rail} className="grid min-w-0 snap-x snap-mandatory auto-cols-[85%] grid-flow-col gap-3 overflow-x-auto pb-3 @xl:auto-cols-[calc(50%-6px)] @4xl:auto-cols-[calc((100%-24px)/3)]">
      {places.map(place => { const { name, address } = splitPlaceLabel(place.label); return <button type="button" key={place.id} title={place.label} ref={target === place.id ? selected : undefined} aria-current={target === place.id ? 'location' : undefined} onClick={() => onOpen(place.posts[0])} className={cn('min-w-0 snap-start cursor-pointer overflow-hidden rounded-ui-xl border border-solid bg-card p-0 text-start text-foreground', target === place.id ? 'border-primary ring-2 ring-inset ring-primary' : 'border-border-subtle')}>
        <div className="relative isolate flex min-h-60 items-end p-4 text-white">
          <TravelCover dark src={place.url} destination={place.label} className="absolute inset-0 -z-20 size-full"/>
          <div className="absolute inset-0 -z-10 bg-linear-to-t from-black/80 to-transparent"/>
          <div className="grid min-w-0 gap-1">
            <strong className="line-clamp-2 wrap-anywhere text-xl font-bold">{name}</strong>
            {address && <span className="line-clamp-1 wrap-anywhere text-sm text-white/80">{address}</span>}
          </div>
        </div>
        <div className="flex items-center justify-between gap-2 p-4 text-sm"><span>{formatUiNumber(place.count,locale)}{more ? '+' : ''} {t('profile.previewCheckIns', { count: place.count })}</span><ChevronRight size={16}/></div>
      </button> })}
    </div>
  </section>
}
