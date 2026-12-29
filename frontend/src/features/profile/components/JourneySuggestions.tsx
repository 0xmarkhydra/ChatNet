import { Heart, Star } from 'lucide-react'
import { useUiTranslation, useUiLocale } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { cn } from '@/shared/lib/utils'
import type { TravelPrivateState } from '../hooks/useTravelPrivate'
import { placeSuggestions } from '../utils/placeSuggestions'
import TravelCover from './TravelCover'

type Props = { visited: ReadonlySet<string>; privateData: TravelPrivateState; onOpen: (code: string) => void }

export default function JourneySuggestions({ visited, privateData, onOpen }: Props) {
  const t = useUiTranslation(), locale = useUiLocale()
  const places = placeSuggestions(visited, new Date().getMonth() + 1)
  if (!places.length) return null
  const country = new Intl.DisplayNames([locale], { type: 'region' }).of('VN') ?? 'VN'
  return <section className="@container grid min-w-0 gap-3">
    <h3 className="m-0 text-ui-section font-bold">{t('profile.placesNext', { country })}</h3>
    <ul className="m-0 grid list-none gap-3.5 p-0 @xl:grid-cols-3">
      {places.map(({ code, name, stay, wait, from }) => {
        const saved = privateData.wishes.includes(code)
        return <li key={code} className="grid min-w-0 gap-1 rounded-ui-xl border border-solid border-border-subtle bg-card p-1.5">
          <button type="button" onClick={() => onOpen(code)} className="relative isolate flex min-h-42 min-w-0 cursor-pointer items-end overflow-hidden rounded-ui-lg border-0 p-4 text-start text-white focus-visible:outline-2 focus-visible:outline-primary">
            <TravelCover dark destination={name} className="absolute inset-0 -z-20 size-full" />
            <span className="absolute inset-0 -z-10 bg-linear-to-t from-black/80 to-transparent" />
            <span className="grid min-w-0">
              <strong className="text-xl font-bold wrap-anywhere">{name}</strong>
              <span className="text-ui-caption font-semibold">{wait ? t('profile.placesFromMonth', { month: from }) : t('profile.placesInSeason')}</span>
            </span>
          </button>
          <div className="flex items-center justify-between gap-2 px-2 text-ui-caption text-muted-foreground">
            <span className="flex items-center gap-1"><Star size={14} aria-hidden="true" />{t('profile.placeNoRating')}</span>
            <span>{t('profile.placesStay', { days: stay })}</span>
            <Button variant="ghost" size="icon" aria-label={t('profile.travelWish') + ' · ' + name} aria-pressed={saved} disabled={!privateData.writable}
              onClick={() => void privateData.mutate({ kind: 'wish', code, saved: !saved })}>
              <Heart className={cn(saved && 'fill-rose-600 text-rose-600')} />
            </Button>
          </div>
        </li>
      })}
    </ul>
    <p className="m-0 text-ui-caption text-muted-foreground">{t('profile.placesSeasonNote')}</p>
  </section>
}
