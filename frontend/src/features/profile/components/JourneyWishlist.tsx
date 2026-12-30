import type { ReactNode } from 'react'
import { Heart, MapPin, Plus, X } from 'lucide-react'
import { useUiTranslation, formatUiNumber, useUiLocale } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { cn } from '@/shared/lib/utils'
import type { TravelPrivateState } from '../hooks/useTravelPrivate'
import { placeSeason, placeSuggestions } from '../utils/placeSuggestions'
import TravelCover from './TravelCover'

type Props = {
  places: { code: string; label: string }[]
  visited: ReadonlySet<string>
  privateData: TravelPrivateState
  onOpen: (code: string) => void
  onExplore: () => void
  onSave: () => void
  planAction?: (destination: string) => ReactNode
}

const months = Array.from({ length: 12 }, (_, i) => i + 1)
const row = 'grid min-w-0 grid-cols-[minmax(0,1fr)_auto] items-center gap-3 border-0 border-b border-solid border-border-subtle py-3 last:border-b-0 @2xl:grid-cols-[minmax(0,220px)_minmax(0,1fr)_auto]'
const actions = 'items-center justify-end gap-1 @2xl:w-56'
const strip = 'col-span-2 row-start-2 grid grid-cols-12 gap-1 @2xl:col-span-1 @2xl:col-start-2 @2xl:row-start-1'

/** Wished places against their best months, followed by ideas to add. */
export default function JourneyWishlist({ places, visited, privateData, onOpen, onExplore, onSave, planAction }: Props) {
  const t = useUiTranslation(), locale = useUiLocale()
  const month = new Date().getMonth() + 1
  const rows = places.map(place => ({ ...place, ...placeSeason(place.code, month) })).sort((a, b) => a.wait - b.wait)
  const ideas = placeSuggestions(new Set([...visited, ...privateData.wishes]), month)
  const wish = (code: string, saved: boolean) => void privateData.mutate({ kind: 'wish', code, saved })
  const when = ({ best, wait, from }: ReturnType<typeof placeSeason>) =>
    !best.length ? t('profile.placesAnyTime') : wait ? t('profile.placesFromMonth', { month: from }) : t('profile.placesInSeason')
  return <div className="@container grid min-w-0 gap-4">
    {privateData.error && <p role="alert" className="m-0 text-ui-label">{t('profile.travelSaveError')}</p>}
    {rows.length ? <section className="rounded-ui-xl border border-solid border-border-subtle bg-card px-4 py-1">
      <div className={cn(row, 'text-ui-label')}>
        <strong>{t('profile.placesWhen')}</strong>
        <div aria-hidden="true" className={strip}>{months.map(value => <span key={value} className={cn('text-center text-ui-caption text-muted-foreground', value === month && 'font-bold text-foreground')}>{formatUiNumber(value, locale)}</span>)}</div>
        <span className={cn(actions, 'hidden @2xl:flex')} />
      </div>
      {rows.map(place => <div key={place.code} className={row}>
        <button type="button" onClick={() => onOpen(place.code)} className="flex min-w-0 cursor-pointer items-center gap-3 rounded-ui-md border-0 bg-transparent p-0 text-start text-foreground focus-visible:outline-2 focus-visible:outline-primary">
          <TravelCover dark destination={place.label} className="size-13 shrink-0 overflow-hidden rounded-ui-lg" />
          <span className="grid min-w-0">
            <strong className="truncate text-ui-body font-bold">{place.label}</strong>
            <small className={cn('text-ui-caption', place.wait ? 'text-muted-foreground' : 'font-bold text-success')}>{when(place)}</small>
          </span>
        </button>
        <div role="img" aria-label={t('profile.placesBestMonths', { months: place.best.map(value => formatUiNumber(value, locale)).join(', ') || '—' })} className={strip}>
          {months.map(value => <i key={value} className={cn('h-6 rounded-xs', place.best.includes(value) ? 'bg-success/70' : 'bg-muted', value === month && 'ring-2 ring-foreground ring-inset')} />)}
        </div>
        <div className={cn(actions, 'col-start-2 row-start-1 flex @2xl:col-start-3')}>
          {planAction?.(place.label)}
          <Button variant="ghost" size="icon" aria-label={t('profile.placesRemoveWish', { name: place.label })} disabled={!privateData.writable} onClick={() => wish(place.code, false)}><X /></Button>
        </div>
      </div>)}
    </section> : !privateData.loading && <section className="grid justify-items-center gap-3 rounded-ui-xl bg-card p-8 text-center">
      <Heart size={48} aria-hidden="true" className="text-primary" />
      <h3 className="m-0 text-ui-section font-bold">{t('profile.placesWishEmpty')}</h3>
      <p className="m-0 text-muted-foreground">{t('profile.placesWishHint')}</p>
      <Button onClick={onExplore}>{t('profile.placesExplore')}</Button>
    </section>}
    <div className="flex flex-wrap items-center justify-between gap-2">
      <h3 className="m-0 text-ui-section font-bold">{t('profile.placesAddMore')}</h3>
      <Button variant="outline" onClick={onSave}><MapPin />{t('profile.previewSavePlace')}</Button>
    </div>
    <ul className="m-0 grid list-none gap-3 p-0 @2xl:grid-cols-3">
      {ideas.map(idea => <li key={idea.code} className="min-w-0">
        <button type="button" disabled={!privateData.writable} onClick={() => wish(idea.code, true)} className="flex w-full min-w-0 cursor-pointer items-center gap-3 rounded-ui-xl border border-solid border-border-subtle bg-card p-2.5 text-start text-foreground hover:border-primary focus-visible:outline-2 focus-visible:outline-primary">
          <TravelCover dark destination={idea.name} className="size-14 shrink-0 overflow-hidden rounded-ui-lg" />
          <span className="grid min-w-0 flex-1">
            <strong className="truncate text-ui-body font-bold">{idea.name}</strong>
            <small className="text-ui-caption text-muted-foreground">{when(idea)}</small>
          </span>
          <Plus size={18} aria-hidden="true" className="shrink-0 text-primary" />
        </button>
      </li>)}
    </ul>
    <p className="m-0 text-ui-caption text-muted-foreground">{t('profile.placesSeasonNote')}</p>
  </div>
}
