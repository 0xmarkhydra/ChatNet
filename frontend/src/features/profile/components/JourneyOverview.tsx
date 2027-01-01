import { useEffect, useRef } from 'react'
import { useUiTranslation, useUiLocale, formatUiNumber, formatUiDate } from '@/shared/i18n/locale'
import { cn } from '@/shared/lib/utils'
import type { Post } from '../../feed'
import { splitPlaceLabel, type Footprint } from '../utils/travelEntries'
import TravelCover from './TravelCover'

export function FootprintPlaces({ places, target, onOpen, more }: { places: Footprint[]; target: string | null; onOpen: (post: Post) => void; more: boolean }) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const selected = useRef<HTMLButtonElement>(null)
  const hasTarget = places.some(place => place.id === target)
  useEffect(() => {
    if (!target || !hasTarget || !selected.current) return
    selected.current.scrollIntoView({ block: 'nearest', inline: 'center', behavior: 'instant' })
    selected.current.focus({ preventScroll: true })
  }, [target, hasTarget])
  if (!places.length) return null
  const years = new Map<string, Footprint[]>()
  for (const place of places) {
    const year = place.posts[0].createdAt.slice(0, 4)
    years.set(year, [...years.get(year) ?? [], place])
  }
  return <section className="@container grid min-w-0 gap-3">
    <h3 className="m-0 text-ui-section font-bold">{t('profile.previewMyFootprints')}</h3>
    <div className="grid min-w-0 rounded-ui-xl border border-solid border-border-subtle bg-card px-4">
      {[...years].map(([year, items]) => <div key={year} className="grid min-w-0 gap-2 border-0 border-b border-solid border-border-subtle py-4 last:border-b-0 @xl:grid-cols-[64px_minmax(0,1fr)]">
        <h4 className="m-0 text-ui-section font-bold">{year}</h4>
        <ol className="m-0 grid min-w-0 list-none grid-cols-[repeat(auto-fill,minmax(130px,1fr))] gap-y-4 p-0">
          {items.map(place => { const { name, address } = splitPlaceLabel(place.label); const date = new Date(place.posts[0].createdAt); return <li key={place.id} className="relative min-w-0 before:absolute before:inset-x-0 before:top-9 before:border-0 before:border-t-2 before:border-dashed before:border-border">
            <button type="button" title={place.label} ref={target === place.id ? selected : undefined} aria-current={target === place.id ? 'location' : undefined} onClick={() => onOpen(place.posts[0])} className={cn('relative grid w-full min-w-0 cursor-pointer justify-items-center gap-0.5 rounded-ui-lg border-0 bg-transparent p-1 text-center text-foreground focus-visible:outline-2 focus-visible:outline-primary', target === place.id && 'bg-primary/10')}>
              <TravelCover dark src={place.url} destination={place.label} className="size-17 overflow-hidden rounded-full ring-2 ring-primary ring-offset-4 ring-offset-card" />
              {Number.isFinite(date.getTime()) && <time className="mt-1.5 text-ui-caption font-bold text-primary" dateTime={place.posts[0].createdAt}>{formatUiDate(date, locale, { day: '2-digit', month: '2-digit' })}</time>}
              <strong className="line-clamp-2 max-w-full wrap-anywhere text-ui-body font-bold">{name}</strong>
              {address && <span className="max-w-full truncate text-ui-caption text-muted-foreground">{address}</span>}
              {place.count > 1 && <span className="text-ui-caption text-muted-foreground">{formatUiNumber(place.count, locale)}{more ? '+' : ''} {t('profile.previewCheckIns', { count: place.count })}</span>}
            </button>
          </li> })}
        </ol>
      </div>)}
    </div>
  </section>
}
