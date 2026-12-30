import { useState, type ReactNode } from 'react'
import { Heart, Star, Sun } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { cn } from '@/shared/lib/utils'
import type { TravelPrivateState } from '../hooks/useTravelPrivate'
import { themePlaces, type PlaceTheme } from '../utils/placeSuggestions'
import TravelCover from './TravelCover'

type Props = {
  visited: ReadonlySet<string>
  privateData: TravelPrivateState
  onOpen: (code: string) => void
  planAction?: (destination: string) => ReactNode
}

const themes = [
  ['all', 'profile.travelFilterAll'], ['sea', 'profile.placesThemeSea'], ['hill', 'profile.placesThemeHill'],
  ['old', 'profile.placesThemeOld'], ['town', 'profile.placesThemeTown'],
] as const

export default function JourneyExplore({ visited, privateData, onOpen, planAction }: Props) {
  const t = useUiTranslation()
  const [theme, setTheme] = useState<PlaceTheme>('all')
  const [first, ...rest] = themePlaces(theme, new Date().getMonth() + 1)
  const when = (place: typeof first) => place.wait ? t('profile.placesFromMonth', { month: place.from }) : t('profile.placesInSeason')
  const actions = ({ code, name }: typeof first) => {
    const saved = privateData.wishes.includes(code)
    return <div className="flex flex-wrap gap-2">
      <Button variant="outline" aria-label={t('profile.travelWish') + ' · ' + name} aria-pressed={saved} disabled={!privateData.writable}
        onClick={() => void privateData.mutate({ kind: 'wish', code, saved: !saved })}>
        <Heart className={cn(saved && 'fill-rose-600 text-rose-600')} />{t(saved ? 'profile.travelSavedHere' : 'profile.travelWish')}
      </Button>
      {planAction?.(name)}
    </div>
  }
  const cover = ({ code, name }: typeof first, className: string, children?: ReactNode) =>
    <button type="button" aria-label={name} onClick={() => onOpen(code)} className={cn('relative isolate flex min-w-0 cursor-pointer items-end overflow-hidden border-0 p-4 text-start text-white focus-visible:outline-2 focus-visible:outline-primary', className)}>
      <TravelCover dark destination={name} className="absolute inset-0 -z-20 size-full" />
      {children}
    </button>
  return <div className="@container grid min-w-0 gap-4">
    <div role="group" aria-label={t('profile.placesExplore')} className="flex flex-wrap gap-2">
      {themes.map(([id, label]) => <Button key={id} className="rounded-full" variant={theme === id ? 'default' : 'outline'} aria-pressed={theme === id} onClick={() => setTheme(id)}>{t(label)}</Button>)}
    </div>
    {privateData.error && <p role="alert" className="m-0 text-ui-label">{t('profile.travelSaveError')}</p>}
    <article className="grid min-w-0 overflow-hidden rounded-ui-xl border border-solid border-border-subtle bg-card @2xl:grid-cols-[minmax(0,1.2fr)_minmax(0,1fr)]">
      {cover(first, 'min-h-72 rounded-none', <>
        <span className="absolute inset-0 -z-10 bg-linear-to-t from-black/80 to-transparent" />
        <span className="absolute start-3 top-3 flex items-center gap-1.5 rounded-full bg-card px-3 py-1.5 text-ui-caption font-semibold text-foreground"><Sun size={16} aria-hidden="true" />{when(first)}</span>
        <span className="grid min-w-0"><strong className="text-3xl font-bold wrap-anywhere">{first.name}</strong><span className="text-ui-label">{first.spot}</span></span>
      </>)}
      <div className="grid min-w-0 content-center gap-3 p-6">
        <p className="m-0 text-ui-body">{t(`profile.placeAbout_${first.code}`)}</p>
        <p className="m-0 flex items-center gap-2 text-ui-caption text-muted-foreground"><Star size={14} aria-hidden="true" />{t('profile.placeNoRating')} · {t('profile.placesStay', { days: first.stay })}</p>
        <ol className="m-0 grid gap-1 ps-5 text-ui-label">{t(`profile.placeTodo_${first.code}`).split('\n').map(item => <li key={item}>{item}</li>)}</ol>
        {actions(first)}
      </div>
    </article>
    <ul className="m-0 grid list-none gap-3.5 p-0 @2xl:grid-cols-2">
      {rest.map(place => <li key={place.code} className="grid min-w-0 grid-cols-[minmax(0,2fr)_minmax(0,3fr)] gap-3 rounded-ui-xl border border-solid border-border-subtle bg-card p-2">
        {cover(place, 'min-h-35 rounded-ui-lg')}
        <div className="grid min-w-0 content-center gap-1 py-1">
          <h3 className="m-0 flex flex-wrap items-center gap-2 text-ui-section font-bold">{place.name}
            {visited.has(place.code) && <span className="rounded-full bg-muted px-2 py-0.5 text-ui-caption font-semibold text-muted-foreground">{t('profile.travelVisited')}</span>}
          </h3>
          <p className={cn('m-0 text-ui-caption', place.wait ? 'text-muted-foreground' : 'font-bold text-success')}>{when(place)} · {t('profile.placesStay', { days: place.stay })}</p>
          <p className="m-0 line-clamp-2 text-ui-caption text-muted-foreground">{t(`profile.placeTodo_${place.code}`).split('\n').slice(0, 2).join(', ')}</p>
          {actions(place)}
        </div>
      </li>)}
    </ul>
    <p className="m-0 text-ui-caption text-muted-foreground">{t('profile.placesSeasonNote')}</p>
  </div>
}
