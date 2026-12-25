import { SaveToCollectionDialog } from '@/features/collection-save'
import { SessionContext } from '@/shared/context/SessionContext'
import DiscoverSearch from './DiscoverSearch'
import DiscoverLoading from './DiscoverLoading'
import { lazy, Suspense, useContext, useMemo, useRef, useState, type ComponentProps } from 'react'
import { ArrowLeft, BookmarkPlus, Bookmark, Check, ChevronDown, List, LocateFixed, Map as MapIcon, MapPin, Navigation } from 'lucide-react'
import { Link, useSearchParams } from 'react-router-dom'
import { Button } from '@/shared/ui/button'
import type { Place } from '@/shared/api/places'
import { formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import PlacePhoto, { hasPlacePhoto, PhotoCredit } from './PlacePhoto'
import { usePlacePage } from '../hooks/usePlacePage'
import { useNavigate } from 'react-router-dom'
import type { ApiRequest } from '@/shared/types/api'
import { getCurrentPositionSmart } from '../lib/geolocation'
import { distanceKm, googleMapsDirections } from '../lib/nearbyPlaces'
import { TripStopPicker } from '../../profile'
import PlaceExperience from './PlaceExperience'
import PlacePosts from './PlacePosts'
import { matchesPlaceCategory, placeCategories } from '../lib/placeCategories'

const NearbyMap = lazy(() => import('./NearbyMap'))
const control = 'h-auto min-h-control-touch min-w-0 whitespace-normal text-ui-label'
const toggleControl = control + ' aria-pressed:border-primary/30 aria-pressed:bg-secondary aria-pressed:text-primary'
const labels = {province:'discover.province', area:'discover.area', poi:'discover.poi'} as const
type Location = {latitude:number; longitude:number}
function PlaceSelect({ children, ...props }: ComponentProps<'select'>) {
  return <div className="relative min-w-0 max-w-full">
    <select {...props} className="box-border min-h-control-touch w-full max-w-full appearance-none rounded-ui-md border border-border bg-card py-1.5 pl-3 pr-9 text-ui-label font-medium text-foreground outline-none hover:bg-accent focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2">
      {children}
    </select>
    <ChevronDown size={16} aria-hidden="true" className="pointer-events-none absolute right-3 top-1/2 -translate-y-1/2 text-muted-foreground"/>
  </div>
}

function Attribution({place}: {place?: Place}) {
  return <small className="text-xs text-muted-foreground">
    <a className="underline" rel="noreferrer" target="_blank" href="https://data.humdata.org/dataset/cod-ab-vnm">GSO · OCHA / HDX (CC BY-IGO)</a>
    {' · '}<a className="underline" rel="noreferrer" target="_blank" href={place?.source?.startsWith('Q') ? 'https://www.wikidata.org/wiki/' + place.source : 'https://www.wikidata.org/'}>Wikidata (CC0)</a>
  </small>
}

export default function PlaceDiscovery({request, placeId, search, username, onCheckIn}: {
  request:ApiRequest; placeId:string|null; search:string; username?:string; onCheckIn?:(place:{id:string; name:string})=>void
}) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const [params, setParams] = useSearchParams()
  const text = params.get('destination') ?? search
  const province = params.get('region') ?? ''
  const category = placeCategories.find(key => key === params.get('category'))
  const onlySaved = params.has('bookmarks')
  const map = params.has('map')
  function filter(key: string, value: string) {
    const next = new URLSearchParams(params)
    if (value || key === 'destination') next.set(key,value)
    else next.delete(key)
    setParams(next, {replace:true})
  }
  function destination(id?: string) {
    const next = new URLSearchParams(params)
    next.set('tab','places')
    if (id) next.set('place',id)
    else next.delete('place')
    if (text.trim() || search) next.set('destination',text.trim())
    return '/discover?' + next
  }
  const session = useContext(SessionContext)
  const [collectionTarget, setCollectionTarget] = useState<Place | null>(null)
  const [collectionNotice, setCollectionNotice] = useState('')
  const [position, setPosition] = useState<Location | null>(null)
  const locationRequest = useRef(0)
  const [locating, setLocating] = useState(false)
  const [denied, setDenied] = useState(false)
  const [radius, setRadius] = useState(25)
  const [saves, setSaves] = useState<Record<string,boolean>>({})
  const [busy, setBusy] = useState('')
  const [failed, setFailed] = useState('')
  const lock = useRef(false)
  const query = text.trim().slice(0,100)
  const navigate = useNavigate()
  const result = usePlacePage(request, {query,province,category,saved:onlySaved}, placeId, map || !!position)
  const places = result.data?.items
  const visible = useMemo(() => {
    const filtered = (places ?? []).filter(p => (!province || p.provinceCode === province) &&
      (!category || matchesPlaceCategory(p,category)) &&
      (!onlySaved || (saves[p.id] ?? p.saved)))
    if (!position) return filtered
    const km = (p: Place) => distanceKm(position.latitude,position.longitude,p.latitude,p.longitude)
    return filtered.filter(p => km(p) <= radius).sort((a,b) => km(a)-km(b))
  }, [places, province, category, onlySaved, saves, radius, position])
  async function locate() {
    if (position) { setPosition(null); return }
    if (locating) return
    const attempt = ++locationRequest.current
    setLocating(true)
    try {
      const {coords} = await getCurrentPositionSmart()
      if (attempt !== locationRequest.current) return
      setPosition({latitude:coords.latitude, longitude:coords.longitude})
      setDenied(false)
    } catch { if (attempt === locationRequest.current) setDenied(true) }
    finally { if (attempt === locationRequest.current) setLocating(false) }
  }
  async function toggle(item:Place) {
    if (lock.current) return
    lock.current = true
    const next = !(saves[item.id] ?? item.saved)
    setBusy(item.id); setFailed('')
    try {
      const response = await request('/api/feed/places/' + encodeURIComponent(item.id) + '/save', {method:next?'PUT':'DELETE'})
      if (!response.ok) throw Error('Saving place failed')
      setSaves(old => ({...old, [item.id]:next}))
    } catch { setFailed(item.id) }
    finally { lock.current = false; setBusy('') }
  }
  function collectionButton(p: Place, full = false) {
    return session && <Button variant="outline" type="button" className="min-h-control-touch shadow-ui-sm" aria-label={t('profile.boardSaveTo') + ' \u00b7 ' + p.name} title={t('profile.boardSaveTo')}
      onClick={() => { setCollectionNotice(''); setCollectionTarget(p) }}><BookmarkPlus size={17}/>{full && t('profile.boardSaveTo')}</Button>
  }
  const collectionDialog = collectionTarget && <SaveToCollectionDialog request={request} reference={{ placeId: collectionTarget.id, postId: null }} title={collectionTarget.name}
    onClose={() => setCollectionTarget(null)} onSaved={setCollectionNotice} />

  function saveButton(p:Place, full=false) {
    const saved = saves[p.id] ?? p.saved
    const title = t(saved ? 'discover.unsavePlace' : 'discover.savePlace')
    return <Button variant={full && !saved && !onCheckIn ? 'default' : 'outline'} className={full && !saved ? control + (onCheckIn ? '' : ' text-primary-foreground!') : toggleControl + (full ? '' : ' size-control-touch px-0')} aria-label={title + ' · ' + p.name} title={title}
      disabled={!!busy} aria-pressed={saved} onClick={() => void toggle(p)}>
      {saved ? <Check size={17} aria-hidden="true"/> : <Bookmark size={17} aria-hidden="true"/>}{full && title}
    </Button>
  }
  function card(p:Place) {
    const km = position ? distanceKm(position.latitude,position.longitude,p.latitude,p.longitude) : null
    return <article key={p.id} className="group/photo relative flex min-w-0 flex-col overflow-hidden rounded-ui-lg border border-border bg-card shadow-ui-sm transition-colors hover:border-primary/50 focus-within:ring-2 focus-within:ring-ring">
      <Link id={'place-' + p.id} to={destination(p.id)} className="group grid min-w-0 gap-3 text-foreground no-underline hover:text-primary">
        <span className={hasPlacePhoto(p) ? 'block aspect-video overflow-hidden' : 'block h-20 overflow-hidden'}><PlacePhoto place={p} /></span>
        <span className="min-w-0 px-3 pb-2"><strong className="block wrap-anywhere">{p.name}</strong>
          <small className="text-muted-foreground">{t(labels[p.kind])}{p.kind !== 'province' && ' · ' + p.province}</small>
          {km !== null && <small className="block text-primary">
            {km < 0.1 ? t('discover.under100') : t('discover.distance', {count:formatUiNumber(km,locale,{maximumFractionDigits:1})})}
          </small>}
        </span>
      </Link>
      <div className="absolute top-2 right-2 flex gap-1 rounded-ui-md bg-card shadow-ui-sm">{saveButton(p)}{collectionButton(p)}</div>
      <div className="mt-auto px-3 pb-3"><PhotoCredit id={p.id} /></div>
      {failed === p.id && <small className="w-full text-destructive" role="alert">{t('discover.placeFailure')}</small>}
    </article>
  }
  const error = <Button variant="outline" className={control + ' justify-self-start'} onClick={result.load}>{t('discover.placeFailure')} · {t('common.retry')}</Button>
  const loading = <DiscoverLoading layout={placeId?'list':'places'}/>
  const empty = <p className="rounded-xl bg-secondary p-5 text-center">{t('discover.placeEmpty')}</p>
  if (placeId) {
    const p = result.data?.items.find(item => item.id === placeId)
    const parent = result.data?.items.find(item => item.kind === 'province' && item.id !== placeId && item.provinceCode === p?.provinceCode)
    return <section className="grid min-w-0 gap-4">
      <Button asChild variant="ghost" className={control + ' justify-self-start px-3 text-primary no-underline'}>
        <Link to={destination()}><ArrowLeft size={17} aria-hidden="true"/>{t('discover.places')}</Link>
      </Button>
      {result.failed ? error : !result.data || result.loading ? loading : !p ? empty : <>
        <header className="group/photo grid gap-3 rounded-2xl border border-border bg-card p-5">
          <div className="flex min-w-0 flex-wrap items-start justify-between gap-3">
            <div className="min-w-0"><small className="text-muted-foreground">{t(labels[p.kind])} · {parent ? <Link to={destination(parent.id)} className="text-primary underline">{parent.name}</Link> : p.kind === 'province' ? 'VN' : p.province}</small>
              <h2 className="m-0 wrap-anywhere text-ui-display font-bold">{p.name}</h2></div>
          </div>
          {failed === p.id && <span role="alert">{t('discover.placeFailure')}</span>}
          <div className={hasPlacePhoto(p) ? 'h-48 overflow-hidden rounded-ui-md md:h-72' : 'hidden'}><PlacePhoto place={p} priority /></div>
          <PhotoCredit id={p.id} />
          <div className="grid min-w-0 grid-cols-2 gap-2 sm:flex sm:flex-wrap [&>*]:min-w-0 [&>*]:px-2 sm:[&>*]:px-4">
            {onCheckIn && <Button className={control + ' text-primary-foreground!'} onClick={() => onCheckIn({id:p.id,name:p.name})}><MapPin size={17}/>{t('feed.checkInShort')}</Button>}
            {username && <TripStopPicker key={p.id} request={request} username={username} place={p}/>}
            {saveButton(p,true)}{collectionButton(p,true)}
            <Button variant="outline" asChild className={control}>
              <a href={googleMapsDirections(p)} target="_blank" rel="noopener noreferrer"
                title={t('common.ui.directionsTo',{v1:p.name}) + ' · Google Maps'} className="no-underline text-foreground!">
                <Navigation size={16} aria-hidden="true"/>{t('common.ui.directionsTo',{v1:p.name})}
              </a>
            </Button>
          </div>
          {onCheckIn && <small className="text-muted-foreground">{t('feed.publicGpsHint')}</small>}
          {collectionNotice && <p role="status" className="text-ui-label text-primary">{collectionNotice}</p>}
          {collectionDialog}
          <Attribution place={p}/>
          <Link className="inline-flex min-h-control-touch items-center text-ui-label font-medium text-primary underline" to={'/discover?' + new URLSearchParams({tab:'travel',place:p.id})}>{t('discover.hubNav')}</Link>
        </header>
        <PlaceExperience key={'experience-' + p.id} place={p} items={result.data.items} destination={destination} request={request}/>
        <PlacePosts key={p.id + ':' + (category ?? '')} place={p} request={request}
          initialCategory={category && matchesPlaceCategory(p,category) ? category : undefined}/>
      </>}
    </section>
  }
  return <section className="grid min-w-0 gap-4">
    <header className="grid gap-3 rounded-2xl border border-border bg-card p-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 className="text-xl font-bold">{t('discover.places')}</h2>
        <Button variant="outline" className={control} onClick={() => filter('map',map ? '' : '1')}>
          {map ? <List size={16}/> : <MapIcon size={16}/>}{t(map ? 'discover.listView' : 'discover.map')}
        </Button>
      </div>
      <DiscoverSearch label="discover.placeQuery" value={text} onChange={value=>filter('destination',value)}/>
      <div className="grid grid-cols-2 gap-2 sm:flex sm:flex-wrap [&>div:first-child]:col-span-2">
        <PlaceSelect aria-label={t('discover.province')} value={province} onChange={e => filter('region',e.target.value)}>
          <option value="">{t('discover.allRegions')}</option>
          {result.regions.map(p => <option value={p.id} key={p.id}>{p.name}</option>)}
        </PlaceSelect>
        <Button variant="outline" className={toggleControl} aria-pressed={onlySaved} onClick={() => filter('bookmarks',onlySaved ? '' : '1')}><Bookmark size={16}/>{t('discover.savedPlaces')}</Button>
        <Button variant="outline" className={toggleControl} disabled={locating} aria-pressed={!!position} onClick={() => void locate()}><LocateFixed size={16}/>{t(locating ? 'discover.locating' : 'discover.nearPlaces')}</Button>
        {position && <PlaceSelect aria-label={t('discover.searchRadius')} value={radius} onChange={e => setRadius(Number(e.target.value))}>
          {[5,10,25,50,100].map(n => <option key={n} value={n}>{formatUiNumber(n,locale)} km</option>)}
        </PlaceSelect>}
      </div>
      <div className="grid min-w-0 grid-cols-3 gap-2 sm:flex sm:flex-wrap [&>button]:px-1 sm:[&>button]:px-3" role="group" aria-label={t('discover.placeCategories')}>
        <Button variant="outline" className={toggleControl + ' rounded-full'} aria-pressed={!category} onClick={() => filter('category','')}>{t('common.all')}</Button>
        {placeCategories.map(key => <Button key={key} variant="outline" className={toggleControl + ' rounded-full'}
          aria-pressed={category === key} onClick={() => filter('category',category === key ? '' : key)}>{t(`discover.${key}`)}</Button>)}
      </div>
      {denied && <p role="status">{t('discover.geoOff')}</p>}
      {position && <small>{t('discover.placeDistance')}</small>}
    </header>
    {(category || province || onlySaved || position || query) && <div className="flex flex-wrap items-center justify-between gap-2">
      {result.data && !result.failed && <span role="status" className="text-ui-label text-muted-foreground">{t('discover.placeResults',{count:formatUiNumber(!position && result.data.nextOffset ? result.data.total : visible.length,locale)})}</span>}
      <Button variant="ghost" className={control} onClick={() => {
        ++locationRequest.current
        setLocating(false); setPosition(null); setDenied(false)
        const next = new URLSearchParams(params)
        for (const key of ['region','category','bookmarks','destination']) next.delete(key)
        if (search) next.set('destination','')
        setParams(next,{replace:true})
      }}>{t('discover.resetFilters')}</Button>
    </div>}
    {!result.data ? (result.failed ? error : loading) : <>
      {map && visible.length > 0 && <Suspense fallback={<DiscoverLoading layout="map"/>}><NearbyMap catalog location={position ?? visible[0]} places={visible} selected={null}
        onSelect={id => {
          const card = document.getElementById('place-' + id)
          if (card) card.focus()
          else void navigate(destination(id))
        }} onShowList={() => filter('map','')}/></Suspense>}
      <div className="grid min-w-0 grid-cols-[repeat(auto-fill,minmax(min(100%,15rem),1fr))] gap-4">{visible.slice(0,result.count).map(card)}</div>
      {result.failed ? error : result.loading ? <DiscoverLoading layout="places" count={2}/> :
        visible.length > result.count || result.data.nextOffset ?
          <Button variant="outline" className={control} onClick={result.more}>{t('discover.morePlaces')}</Button>
          : !visible.length ? empty : null}
    </>}
    {collectionNotice && <p role="status" className="text-ui-label text-primary">{collectionNotice}</p>}
    {collectionDialog}
    <Attribution/>
  </section>
}
