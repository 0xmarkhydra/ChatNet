import DiscoverLoading from './DiscoverLoading'
import { lazy, Suspense, useMemo, useState } from 'react'
import { Images, Map as MapIcon, MapPin } from 'lucide-react'
import { Link, useNavigate } from 'react-router-dom'
import type { Place } from '@/shared/api/places'
import type { ApiRequest } from '@/shared/types/api'
import { formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { distanceKm } from '../lib/nearbyPlaces'
import PlaceGallery from './PlaceGallery'

const NearbyMap = lazy(() => import('./NearbyMap'))
const control = 'h-auto min-h-control-touch min-w-0 whitespace-normal text-ui-label'
type Props = { request:ApiRequest; place:Place; items:Place[]; destination:(id:string)=>string }

export default function PlaceExperience({ request, place, items, destination }: Props) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const navigate = useNavigate()
  const [panel,setPanel] = useState<'gallery'|'map'|null>(null)
  const nearby = useMemo(() => items.filter(p => p.id !== place.id && p.kind !== 'province')
    .map(p => ({p,km:distanceKm(place.latitude,place.longitude,p.latitude,p.longitude)}))
    .filter(item => item.km <= 50).sort((a,b) => a.km - b.km).slice(0,5), [items,place])
  const pins = useMemo(() => [place,...nearby.map(item => item.p)], [nearby,place])
  return <section className="grid min-w-0 gap-3 rounded-2xl border border-border bg-card p-4">
    <div className="grid min-w-0 grid-cols-[minmax(0,1fr)_auto] gap-2 sm:flex sm:flex-wrap [&>button]:px-2 sm:[&>button]:px-4">
      <Button className={control} variant={panel === 'gallery' ? 'secondary' : 'outline'} aria-expanded={panel === 'gallery'}
        onClick={() => setPanel(panel === 'gallery' ? null : 'gallery')}><Images size={17}/>{t('discover.gallery')}</Button>
      <Button className={control} variant={panel === 'map' ? 'secondary' : 'outline'} aria-expanded={panel === 'map'}
        onClick={() => setPanel(panel === 'map' ? null : 'map')}><MapIcon size={17}/>{t('discover.map')}</Button>
    </div>
    {panel === 'gallery' && <PlaceGallery request={request} placeId={place.id}/>}
    {panel === 'map' && <Suspense fallback={<DiscoverLoading layout="map"/>}>
      <NearbyMap catalog location={place} places={pins} selected={place.id}
        onSelect={id => { if (id !== place.id) void navigate(destination(id)) }} onShowList={() => setPanel(null)}/>
    </Suspense>}
    <div className="grid gap-1">
      <h3 className="text-ui-label font-semibold">{t('discover.aroundPlace',{count:50})}</h3>
      {place.kind === 'province' && <small className="text-muted-foreground">{t('discover.placeDistance')}</small>}
    </div>
    {nearby.length ? <div className="flex flex-wrap gap-2">
      {nearby.map(({p,km}) => <Button asChild key={p.id} variant="secondary" className={control + ' rounded-full px-3 no-underline'}>
        <Link to={destination(p.id)}><MapPin size={15} aria-hidden="true"/><span className="wrap-anywhere">{p.name}</span>
          <small className="shrink-0">{km < 0.1 ? t('discover.under100') : t('discover.distance',{count:formatUiNumber(km,locale,{maximumFractionDigits:1})})}</small>
        </Link>
      </Button>)}
    </div> : <p className="text-ui-label text-muted-foreground">{t('discover.noNearby')}</p>}
  </section>
}
