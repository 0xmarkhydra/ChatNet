import DiscoverLoading from './DiscoverLoading'
import { Link } from 'react-router-dom'
import { ArrowUpRight, MapPin, Search } from 'lucide-react'
import { placeUrl } from '@/shared/api/places'
import { useUiTranslation } from '@/shared/i18n/locale'
import type { ApiRequest } from '@/shared/types/api'
import { Button } from '@/shared/ui/button'
import { usePlaces } from '../hooks/usePlaces'
import PlacePhoto, { PhotoCredit } from './PlacePhoto'

export default function DestinationPreview({ request, search, onSearch }: {
  request: ApiRequest; search: string; onSearch: (query: string) => void
}) {
  const t = useUiTranslation()
  const { data, retry } = usePlaces(request, search.trim(), true, 3)
  const picks = data?.items ?? []
  return <section className="grid min-w-0 gap-ui-3" aria-labelledby="explore-feature-title">
    <div className="flex flex-wrap items-center justify-between gap-ui-3">
      <h2 id="explore-feature-title">{t('discover.heroTitle')}</h2>
      <form role="search" aria-label={t('discover.places')} className="flex min-w-0 grow items-center gap-2 rounded-ui-lg border border-border bg-card pr-1 pl-4 shadow-ui-sm focus-within:ring-2 focus-within:ring-ring sm:max-w-sm"
        onSubmit={event => {
          event.preventDefault()
          onSearch(String(new FormData(event.currentTarget).get('destination') ?? '').trim())
        }}>
        <input key={search} name="destination" type="search" defaultValue={search} maxLength={100} aria-label={t('discover.placeQuery')}
          placeholder={t('discover.placeQuery')} className="min-h-control-touch min-w-0 flex-1 appearance-none border-0 bg-transparent text-base outline-none" />
        <Button type="submit" aria-label={t('discover.places')} className="size-11 shrink-0 rounded-ui-md"><Search size={18} /></Button>
      </form>
    </div>
    {!data ? <DiscoverLoading layout="destinations"/>
      : data.error ? <Button variant="outline" className="justify-self-start" onClick={retry}>{t('discover.placeFailure')} · {t('common.retry')}</Button>
      : !picks.length ? <p role="status">{t('discover.placeEmpty')}</p>
      : <div className="flex min-w-0 snap-x gap-ui-3 overflow-x-auto pb-1 md:grid md:grid-cols-[1.5fr_1fr_1fr]">
        {picks.slice(0,3).map((place, index) => <div key={place.id} className="group/photo grid w-4/5 min-w-0 shrink-0 snap-start content-start gap-1 md:w-full">
          <Link to={placeUrl(place.id)} className="group relative isolate block h-52 overflow-hidden rounded-ui-lg bg-muted no-underline focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring lg:h-64">
            <PlacePhoto place={place} priority={index === 0} />
            <span className="absolute inset-x-0 bottom-0 grid gap-1 bg-linear-to-t from-black/90 via-black/60 to-transparent p-4 pt-12 text-white">
              <span className="flex items-center gap-1 text-ui-label"><MapPin size={15} />{place.kind === 'province' ? t('discover.province') : place.province}</span>
              <strong className="flex items-center justify-between gap-2 text-xl leading-tight wrap-anywhere">{place.name}<ArrowUpRight size={20} className="shrink-0" /></strong>
            </span>
          </Link>
          <PhotoCredit id={place.id} />
        </div>)}
      </div>}
  </section>
}
