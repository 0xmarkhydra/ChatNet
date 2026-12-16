import { Link } from 'react-router-dom'
import { ArrowRight, Landmark, MapPin, Compass } from 'lucide-react'
import { placeUrl, type Place } from '@/shared/api/places'
import { useUiTranslation } from '@/shared/i18n/locale'
import type { ApiRequest } from '@/shared/types/api'
import { cn } from '@/shared/lib/utils'
import { usePlaceCatalog } from '../hooks/usePlaceCatalog'
import { placeCover } from '../lib/placeCovers'

const kinds = { province: Landmark, area: Compass, poi: MapPin }
const labels = { province: 'discover.province', area: 'discover.area', poi: 'discover.poi' } as const

/** Pick one place per province so the rail reads as a set of destinations, not a list. */
function pickDestinations(items: Place[], count: number) {
  const provinces = new Set<string>()
  const picked: Place[] = []
  for (const item of items) {
    if (provinces.has(item.provinceCode)) continue
    provinces.add(item.provinceCode)
    picked.push(item)
    if (picked.length === count) break
  }
  return picked
}

type Props = { request: ApiRequest; onSeeAll: () => void }

export default function DestinationSpotlight({ request, onSeeAll }: Props) {
  const trUi = useUiTranslation()
  const { data, retry } = usePlaceCatalog(request, '', true, 80)
  const items = data && !data.error ? pickDestinations(data.items, 6) : []
  if (data && !data.error && items.length === 0) return null
  return <section className="grid min-w-0 gap-ui-3" aria-labelledby="explore-destinations-title">
    <div className="explore-section-heading">
      <h2 id="explore-destinations-title">{trUi('discover.destinationIdeas')}</h2>
      {items.length > 0 && <button type="button" className="explore-view-all" onClick={onSeeAll}>{trUi('common.seeAll')}</button>}
    </div>
    {!data && <>
      <div className="grid grid-cols-2 gap-ui-3 @lg:grid-cols-3" aria-hidden="true">
        {[0, 1, 2].map(index => <div key={index} className="h-32 animate-pulse rounded-ui-lg bg-muted motion-reduce:animate-none" />)}
      </div>
      <p role="status" className="sr-only">{trUi('discover.loadingPlaces')}</p>
    </>}
    {data?.error && <div className="explore-state" role="alert">
      <p>{trUi('discover.placeFailure')}</p>
      <button type="button" onClick={retry}>{trUi('common.retry')}</button>
    </div>}
    {items.length > 0 && <div className="grid grid-cols-2 gap-ui-3 @lg:grid-cols-3">
      {items.map(item => {
        const Icon = kinds[item.kind]
        return <Link key={item.id} to={placeUrl(item.id)}
          className="group relative isolate flex min-h-32 flex-col justify-end overflow-hidden rounded-ui-lg bg-foreground p-ui-3 text-primary-foreground no-underline shadow-ui-sm focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ring">
          <img src={placeCover(item.id)} alt="" loading="lazy" className="absolute inset-0 -z-20 size-full object-cover motion-safe:transition-transform motion-safe:duration-300 group-hover:scale-[1.05]" />
          <span aria-hidden="true" className="absolute inset-0 -z-10 bg-linear-to-t from-foreground via-foreground/45 to-transparent" />
          <span className="mb-1 inline-flex w-fit items-center gap-1 rounded-full bg-card/95 px-ui-2 py-0.5 text-ui-caption font-semibold text-primary">
            <Icon size={12} aria-hidden="true" />{trUi(labels[item.kind])}
          </span>
          <strong className="wrap-anywhere text-ui-body leading-tight">{item.name}</strong>
          <small className={cn('text-ui-caption text-primary-foreground/85', item.kind === 'province' && 'invisible')}>{item.province}</small>
          <span aria-hidden="true" className="absolute right-ui-3 top-ui-3 grid size-7 place-items-center rounded-full bg-card/90 text-foreground opacity-0 transition-opacity motion-reduce:transition-none group-hover:opacity-100">
            <ArrowRight size={14} />
          </span>
        </Link>
      })}
    </div>}
  </section>
}
