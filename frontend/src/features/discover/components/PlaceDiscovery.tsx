import { lazy, Suspense, useContext, useMemo, useRef, useState } from 'react'
import { ArrowLeft, ArrowRight, Bookmark, BookmarkPlus, Check, Compass, Landmark, List, LocateFixed, Map as MapIcon, MapPin, Search } from 'lucide-react'
import { Link } from 'react-router-dom'
import { placeUrl, type Place } from '@/shared/api/places'
import { useUiTranslation, useUiLocale, formatUiNumber } from '@/shared/i18n/locale'
import { cn } from '@/shared/lib/utils'
import { useScopedState } from '@/shared/hooks/useScopedState'
import type { ApiRequest } from '@/shared/types/api'
import { getCurrentPositionSmart } from '../lib/geolocation'
import { distanceKm } from '../lib/nearbyPlaces'
import { placeCover } from '../lib/placeCovers'
import { usePlaceCatalog } from '../hooks/usePlaceCatalog'
import PlacePosts from './PlacePosts'
import { SaveToCollectionDialog } from '@/features/collection-save'
import { SessionContext } from '@/shared/context/SessionContext'

const NearbyMap = lazy(() => import('./NearbyMap'))
const control = 'inline-flex max-w-full flex-wrap border-solid min-h-control-touch items-center justify-center gap-1.5 rounded-xl border border-border bg-card px-3 text-sm font-medium text-foreground hover:bg-secondary aria-pressed:bg-primary aria-pressed:text-primary-foreground disabled:opacity-60'
const tones = { province: 'bg-secondary text-primary', area: 'bg-composer-media/10 text-composer-media', poi: 'bg-composer-location/10 text-composer-location' }
const kinds = {province: Landmark, area: Compass, poi: MapPin}
const labels = {province:'discover.province', area:'discover.area', poi:'discover.poi'} as const
type Location = {latitude:number; longitude:number}

function Attribution({place}: {place?: Place}) {
  return <small className="text-xs text-muted-foreground">
    <a className="underline" rel="noreferrer" target="_blank" href="https://data.humdata.org/dataset/cod-ab-vnm">GSO · OCHA / HDX (CC BY-IGO)</a>
    {' · '}<a className="underline" rel="noreferrer" target="_blank" href={place?.source.startsWith('Q') ? 'https://www.wikidata.org/wiki/' + place.source : 'https://www.wikidata.org/'}>Wikidata (CC0)</a>
  </small>
}

export default function PlaceDiscovery({request, placeId, search}: {request:ApiRequest; placeId:string|null; search:string}) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const session = useContext(SessionContext)
  const [collectionTarget, setCollectionTarget] = useState<Place | null>(null)
  const [collectionNotice, setCollectionNotice] = useState('')
  const [text, setText] = useScopedState(search, search)
  const [province, setProvince] = useState('')
  const [onlySaved, setOnlySaved] = useState(false)
  const [map, setMap] = useState(false)
  const [position, setPosition] = useState<Location | null>(null)
  const [locating, setLocating] = useState(false)
  const [denied, setDenied] = useState(false)
  const [radius, setRadius] = useState(25)
  const [saves, setSaves] = useState<Record<string,boolean>>({})
  const [busy, setBusy] = useState('')
  const [failed, setFailed] = useState('')
  const lock = useRef(false)
  const all = usePlaceCatalog(request, '', true)
  const query = text.trim().slice(0,100)
  const matching = usePlaceCatalog(request, query, !!query && !placeId)
  const result = query && !placeId ? matching : all
  const places = result.data?.items
  const distance = useMemo(() => {
    if (!position) return null
    return (p: Place) => distanceKm(position.latitude, position.longitude, p.latitude, p.longitude)
  }, [position])
  const visible = useMemo(() => {
    const filtered = (places ?? []).filter(p => (!province || p.provinceCode === province) &&
      (!onlySaved || (saves[p.id] ?? p.saved)))
    if (!distance) return filtered
    return filtered.filter(p => distance(p) <= radius).sort((a,b) => distance(a)-distance(b))
  }, [places, province, onlySaved, saves, radius, distance])
  async function locate() {
    if (position) { setPosition(null); return }
    if (locating) return
    setLocating(true)
    try {
      const {coords} = await getCurrentPositionSmart()
      setPosition({latitude:coords.latitude, longitude:coords.longitude})
      setDenied(false)
    } catch { setDenied(true) }
    finally { setLocating(false) }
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
  function saveButton(p:Place, full=false) {
    const saved = saves[p.id] ?? p.saved
    const title = t(saved ? 'discover.unsavePlace' : 'discover.savePlace')
    return <button type="button" className={cn(control, 'shadow-ui-sm')} aria-label={title + ' · ' + p.name} title={title}
      disabled={!!busy} aria-pressed={saved} onClick={() => void toggle(p)}>
      {saved ? <Check size={17}/> : <Bookmark size={17}/>}{full && title}
    </button>
  }
  function collectionButton(p: Place, full = false) {
    return session && <button type="button" className={cn(control, 'shadow-ui-sm')} aria-label={t('profile.boardSaveTo') + ' \u00b7 ' + p.name} title={t('profile.boardSaveTo')}
      onClick={() => { setCollectionNotice(''); setCollectionTarget(p) }}><BookmarkPlus size={17}/>{full && t('profile.boardSaveTo')}</button>
  }
  const collectionDialog = collectionTarget && <SaveToCollectionDialog request={request} reference={{ placeId: collectionTarget.id, postId: null }} title={collectionTarget.name}
    onClose={() => setCollectionTarget(null)} onSaved={setCollectionNotice} />
  function card(p:Place) {
    const Icon = kinds[p.kind]
    const km = distance?.(p)
    return <article key={p.id} className="group relative isolate flex min-w-0 flex-col overflow-hidden rounded-ui-lg border border-border bg-card shadow-ui-sm transition-shadow hover:shadow-ui-md">
      <div className="relative isolate h-32 min-w-0 overflow-hidden bg-muted">
        <Link id={'place-' + p.id} to={placeUrl(p.id)} className="block size-full text-inherit no-underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ring">
          <img src={placeCover(p.id)} alt="" loading="lazy" className="size-full object-cover motion-safe:transition-transform motion-safe:duration-300 group-hover:scale-[1.04]" />
          <span aria-hidden="true" className="absolute inset-0 bg-linear-to-t from-foreground/85 via-foreground/25 to-transparent" />
          <span className={cn('absolute left-ui-3 top-ui-3 inline-flex items-center gap-1 rounded-full px-ui-2 py-1 text-ui-caption font-semibold shadow-ui-sm', tones[p.kind])}>
            <Icon size={13} aria-hidden="true" />{t(labels[p.kind])}
          </span>
          <span className="absolute inset-x-ui-3 bottom-ui-2 grid gap-0.5 text-primary-foreground">
            <strong className="wrap-anywhere text-ui-subtitle leading-tight">{p.name}</strong>
            <small className="text-ui-caption text-primary-foreground/85">{p.kind === 'province' ? 'VN' : p.province}</small>
          </span>
        </Link>
        <div className="absolute right-ui-2 top-ui-2 flex gap-1">{saveButton(p)}{collectionButton(p)}</div>
      </div>
      <div className="flex min-w-0 flex-wrap items-center justify-between gap-ui-2 p-ui-3">
        <span className="inline-flex min-w-0 items-center gap-1 text-ui-caption text-muted-foreground">
          <MapPin size={14} aria-hidden="true" />
          {km === undefined
            ? <>{t(labels[p.kind])}{p.kind !== 'province' && ' · ' + p.province}</>
            : t('discover.placeDistanceKm', { count: formatUiNumber(km, locale, { maximumFractionDigits: 1 }) })}
        </span>
        <Link to={placeUrl(p.id)} className="inline-flex min-h-control-touch items-center gap-1 rounded-ui-md px-ui-2 text-ui-label font-semibold text-primary no-underline hover:bg-secondary focus-visible:outline-2 focus-visible:outline-ring">
          {t('discover.openPlace')} <ArrowRight size={15} aria-hidden="true" />
        </Link>
      </div>
      {failed === p.id && <small className="px-ui-3 pb-ui-2 text-destructive" role="alert">{t('discover.placeFailure')}</small>}
    </article>
  }
  const error = <button type="button" className={control} onClick={result.retry}>{t('discover.placeFailure')} · {t('common.retry')}</button>
  const loading = <p role="status">{t('common.loadingDots')}</p>
  const empty = <p className="rounded-xl bg-secondary p-5 text-center">{t('discover.placeEmpty')}</p>
  if (placeId) {
    const p = all.data?.items.find(item => item.id === placeId)
    const related = all.data?.items.filter(item => item.id !== placeId && item.provinceCode === p?.provinceCode) ?? []
    return <section className="grid min-w-0 gap-4">
      <Link to="/discover?tab=places" className="inline-flex items-center gap-2 text-primary"><ArrowLeft size={17}/>{t('discover.places')}</Link>
      {!all.data ? loading : all.data.error ? error : !p ? empty : <>
        <header className="grid gap-3 rounded-2xl border border-border bg-card p-5">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div><small className="text-muted-foreground">{t(labels[p.kind])} · {p.kind === 'province' ? 'VN' : p.province}</small>
              <h2 className="text-2xl font-bold">{p.name}</h2></div><div className="flex flex-wrap gap-2">{saveButton(p,true)}{collectionButton(p,true)}</div>
          </div>
          {failed === p.id && <span role="alert">{t('discover.placeFailure')}</span>}
          <Attribution place={p}/>
        </header>
        {related.length > 0 && <div className="flex flex-wrap items-center gap-2">
          <strong>{t('discover.relatedPlaces')}</strong>
          {related.map(item => <Link key={item.id} className={control} to={placeUrl(item.id)}>{item.name}</Link>)}
        </div>}
        <PlacePosts key={p.id} place={p} request={request}/>
      </>}
      {collectionNotice && <p role="status" className="text-ui-label text-primary">{collectionNotice}</p>}
      {collectionDialog}
    </section>
  }
  return <section className="grid min-w-0 gap-4">
    <header className="grid gap-3 rounded-2xl border border-border bg-card p-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 className="text-xl font-bold">{t('discover.places')}</h2>
        <button type="button" className={control} onClick={() => setMap(!map)}>
          {map ? <List size={16}/> : <MapIcon size={16}/>}{t(map ? 'discover.listView' : 'discover.map')}
        </button>
      </div>
      <label className="flex min-w-0 items-center gap-2 rounded-xl bg-muted px-3 focus-within:ring-2 focus-within:ring-primary">
        <Search size={18} className="shrink-0 text-muted-foreground"/>
        <input type="search" className="min-h-control-touch min-w-0 flex-1 border-0 bg-transparent text-base outline-none" maxLength={100} value={text}
          aria-label={t('discover.placeQuery')} placeholder={t('discover.placeQuery')} onChange={e => setText(e.target.value)}/>
      </label>
      <div className="flex flex-wrap gap-2">
        <select className={control} aria-label={t('discover.province')} value={province} onChange={e => setProvince(e.target.value)}>
          <option value="">{t('discover.allRegions')}</option>
          {all.data?.items.filter(p => p.kind === 'province').map(p => <option value={p.provinceCode} key={p.id}>{p.name}</option>)}
        </select>
        <button type="button" className={control} aria-pressed={onlySaved} onClick={() => setOnlySaved(!onlySaved)}><Bookmark size={16}/>{t('discover.savedPlaces')}</button>
        <button type="button" className={control} disabled={locating} aria-pressed={!!position} onClick={() => void locate()}><LocateFixed size={16}/>{t(locating ? 'discover.locating' : 'discover.nearPlaces')}</button>
        {position && <select className={control} aria-label={t('discover.searchRadius')} value={radius} onChange={e => setRadius(Number(e.target.value))}>
          {[5,10,25,50,100].map(n => <option key={n} value={n}>{n} km</option>)}
        </select>}
      </div>
      {denied && <p role="status">{t('discover.geoOff')}</p>}
      {position && <small>{t('discover.placeDistance')}</small>}
    </header>
    {!result.data ? loading : result.data.error ? error : !visible.length ? empty : <>
      {map && <Suspense fallback={loading}><NearbyMap catalog location={visible[0]} places={visible} selected={null}
        onSelect={id => document.getElementById('place-' + id)?.focus()} onShowList={() => setMap(false)}/></Suspense>}
      <div className="grid min-w-0 gap-3 sm:grid-cols-2">{visible.map(card)}</div>
    </>}
    <Attribution/>
    {collectionNotice && <p role="status" className="text-ui-label text-primary">{collectionNotice}</p>}
    {collectionDialog}
  </section>
}
