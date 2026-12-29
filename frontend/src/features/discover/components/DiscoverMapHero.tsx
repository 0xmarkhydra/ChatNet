import { lazy, Suspense, useState } from 'react'
import { Link } from 'react-router-dom'
import { ArrowUpRight, Map as MapIcon, MapPin, Search } from 'lucide-react'
import { placeUrl } from '@/shared/api/places'
import { useUiTranslation } from '@/shared/i18n/locale'
import type { ApiRequest } from '@/shared/types/api'
import { Button } from '@/shared/ui/button'
import { usePlaces } from '../hooks/usePlaces'
import PlacePhoto from './PlacePhoto'

const DiscoverMapCanvas = lazy(() => import('./DiscoverMapCanvas'))

type Props = { request: ApiRequest; search: string; onSearch: (query: string) => void }

/** Desktop Discover opens on a map of places to go, with the chosen place beside it. */
export default function DiscoverMapHero({ request, search, onSearch }: Props) {
  const t = useUiTranslation()
  const { data, retry } = usePlaces(request, search.trim(), true, 10)
  const places = data?.items ?? []
  const [picked, setPicked] = useState<string | null>(null)
  const [mapFailed, setMapFailed] = useState(false)
  const selected = places.find(place => place.id === picked) ?? places[0]

  return (
    <section aria-labelledby="discover-map-title"
      className="hidden min-h-115 grid-cols-[minmax(0,1fr)_21rem] overflow-hidden rounded-2xl border border-solid border-border-subtle bg-card text-foreground app-desktop:grid">
      <div className="relative min-h-115 min-w-0">
        {!mapFailed && places.length > 0 && <Suspense fallback={<div className="size-full animate-pulse bg-(--sovo-surface2)" />}>
          <DiscoverMapCanvas places={places} selected={selected?.id ?? null} onSelect={setPicked} onFailed={() => setMapFailed(true)} />
        </Suspense>}
        {(mapFailed || (data && !places.length)) && <div className="grid size-full place-items-center bg-(--sovo-surface2) p-6 text-center text-muted-foreground">
          <span className="grid justify-items-center gap-2"><MapIcon size={28} aria-hidden="true" />{data?.error ? t('discover.placeFailure') : data && !places.length ? t('discover.placeEmpty') : t('discover.mapUnavailable')}
            {data?.error && <Button variant="outline" onClick={retry}>{t('common.retry')}</Button>}</span>
        </div>}
        <form role="search" aria-label={t('discover.places')}
          className="absolute top-4 left-4 z-10 flex w-90 max-w-[calc(100%-2rem)] items-center gap-2 rounded-ui-lg border border-solid border-border-subtle bg-card/95 pr-1 pl-4 shadow-ui-overlay backdrop-blur-md focus-within:ring-2 focus-within:ring-ring"
          onSubmit={event => {
            event.preventDefault()
            onSearch(String(new FormData(event.currentTarget).get('destination') ?? '').trim())
          }}>
          <input key={search} name="destination" type="search" defaultValue={search} maxLength={100} aria-label={t('discover.placeQuery')}
            placeholder={t('discover.placeQuery')} className="min-h-control-touch min-w-0 flex-1 appearance-none border-0 bg-transparent text-base text-foreground outline-none" />
          <Button type="submit" aria-label={t('discover.places')} className="size-10 shrink-0 rounded-ui-md"><Search size={18} /></Button>
        </form>
      </div>

      <aside className="flex min-w-0 flex-col border-0 border-l border-solid border-border-subtle">
        <header className="px-5 pt-5 pb-3">
          <h2 id="discover-map-title" className="m-0 text-ui-section font-extrabold tracking-[-.02em]">{t('discover.mapTitle')}</h2>
          <p className="m-0 mt-1 text-ui-caption text-muted-foreground">{t('discover.mapHint')}</p>
        </header>
        {selected && <Link to={placeUrl(selected.id)}
          className="group mx-5 grid overflow-hidden rounded-ui-lg border border-solid border-border-subtle text-inherit no-underline focus-visible:ring-2 focus-visible:ring-ring">
          <span className="relative block h-36 overflow-hidden bg-muted"><PlacePhoto place={selected} priority /></span>
          <span className="flex items-start justify-between gap-2 p-3">
            <span className="min-w-0">
              <strong className="block truncate text-base">{selected.name}</strong>
              <span className="flex items-center gap-1 text-ui-caption text-muted-foreground"><MapPin size={13} aria-hidden="true" />{selected.kind === 'province' ? t('discover.province') : selected.province}</span>
            </span>
            <ArrowUpRight size={18} className="mt-0.5 shrink-0 text-primary" aria-hidden="true" />
          </span>
        </Link>}
        <ol className="m-0 mt-3 flex min-h-0 flex-1 list-none flex-col overflow-y-auto px-3 pb-3" aria-label={t('discover.places')}>
          {places.map((place, index) => (
            <li key={place.id}>
              <button type="button" aria-current={place.id === selected?.id || undefined} onClick={() => setPicked(place.id)}
                className="flex w-full cursor-pointer items-center gap-3 rounded-ui-md border-0 bg-transparent px-2 py-2 text-left text-inherit hover:bg-(--sovo-surface-tint) aria-[current]:bg-primary/10 focus-visible:outline-2 focus-visible:outline-primary">
                <span className="grid size-7 shrink-0 place-items-center rounded-full bg-primary/12 text-ui-caption font-bold text-primary" aria-hidden="true">{index + 1}</span>
                <span className="min-w-0 flex-1">
                  <span className="block truncate text-ui-body font-semibold">{place.name}</span>
                  <span className="block truncate text-ui-caption text-muted-foreground">{place.kind === 'province' ? t('discover.province') : place.province}</span>
                </span>
              </button>
            </li>
          ))}
        </ol>
      </aside>
    </section>
  )
}
