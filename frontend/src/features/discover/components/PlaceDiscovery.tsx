import { lazy, Suspense, useEffect, useMemo, useRef, useState } from 'react'
import { ArrowLeft, Bookmark, Check, Compass, Landmark, List, LocateFixed, Map as MapIcon, MapPin, Search } from 'lucide-react'
import { Link } from 'react-router-dom'
import { placeUrl, requestPlaces, type Place } from '@/shared/api/places'
import { formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { useLatest } from '@/shared/hooks/useLatest'
import { useScopedState } from '@/shared/hooks/useScopedState'
import type { ApiRequest } from '@/shared/types/api'
import { getCurrentPositionSmart } from '../lib/geolocation'
import { distanceKm } from '../lib/nearbyPlaces'
import PlacePosts from './PlacePosts'

const NearbyMap = lazy(() => import('./NearbyMap'))
const control = 'inline-flex min-h-control-touch items-center justify-center gap-1.5 rounded-xl border border-border bg-card px-3 text-sm font-medium text-foreground hover:bg-secondary aria-pressed:bg-primary aria-pressed:text-primary-foreground disabled:opacity-60'
const kinds = {province: Landmark, area: Compass, poi: MapPin}
const labels = {province:'discover.province', area:'discover.area', poi:'discover.poi'} as const
type Location = {latitude:number; longitude:number}
type Catalog = {items:Place[]; error?:boolean}

function usePlaces(request: ApiRequest, query: string, enabled: boolean) {
  const api = useLatest(request)
  const [retry, setRetry] = useState(0)
  const [data, setData] = useScopedState<Catalog | null>(JSON.stringify([query, enabled, retry]), null)
  useEffect(() => {
    if (!enabled) return
    const abort = new AbortController()
    const timer = window.setTimeout(async () => {
      try {
        const items = await requestPlaces(api.current, query, abort.signal)
        if (!abort.signal.aborted) setData({items})
      } catch {
        if (!abort.signal.aborted) setData({items:[], error:true})
      }
    }, query ? 250 : 0)
    return () => { abort.abort(); clearTimeout(timer) }
  }, [api, query, enabled, retry, setData])
  return {data, retry: () => setRetry(v => v + 1)}
}

function Attribution({place}: {place?: Place}) {
  return <small className="text-xs text-muted-foreground">
    <a className="underline" rel="noreferrer" target="_blank" href="https://data.humdata.org/dataset/cod-ab-vnm">GSO · OCHA / HDX (CC BY-IGO)</a>
    {' · '}<a className="underline" rel="noreferrer" target="_blank" href={place?.source?.startsWith('Q') ? 'https://www.wikidata.org/wiki/' + place.source : 'https://www.wikidata.org/'}>Wikidata (CC0)</a>
  </small>
}

export default function PlaceDiscovery({request, placeId, search}: {request:ApiRequest; placeId:string|null; search:string}) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const [localSearch, setText] = useScopedState<string | null>(search, null)
  const text = localSearch ?? search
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
  const all = usePlaces(request, '', true)
  const query = text.trim().slice(0,100)
  const matching = usePlaces(request, query, !!query && !placeId)
  const result = query && !placeId ? matching : all
  const places = result.data?.items
  const visible = useMemo(() => {
    const filtered = (places ?? []).filter(p => (!province || p.provinceCode === province) &&
      (!onlySaved || (saves[p.id] ?? p.saved)))
    if (!position) return filtered
    const km = (p: Place) => distanceKm(position.latitude,position.longitude,p.latitude,p.longitude)
    return filtered.filter(p => km(p) <= radius).sort((a,b) => km(a)-km(b))
  }, [places, province, onlySaved, saves, radius, position])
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
    return <button type="button" className={control} aria-label={title + ' · ' + p.name} title={title}
      disabled={!!busy} aria-pressed={saved} onClick={() => void toggle(p)}>
      {saved ? <Check size={17}/> : <Bookmark size={17}/>}{full && title}
    </button>
  }
  function card(p:Place) {
    const km = position ? distanceKm(position.latitude,position.longitude,p.latitude,p.longitude) : null
    const Icon = kinds[p.kind]
    return <article key={p.id} className="flex min-w-0 flex-wrap items-center gap-2 rounded-xl border border-border bg-card p-3">
      <Link id={'place-' + p.id} to={placeUrl(p.id)} className="flex min-w-0 flex-1 items-center gap-3 text-foreground hover:text-primary">
        <span className="grid size-10 shrink-0 place-items-center rounded-xl bg-secondary text-primary"><Icon size={20}/></span>
        <span className="min-w-0"><strong className="block wrap-anywhere">{p.name}</strong>
          <small className="text-muted-foreground">{t(labels[p.kind])}{p.kind !== 'province' && ' · ' + p.province}</small>
          {km !== null && <small className="block text-primary">
            {km < 0.1 ? t('discover.under100') : t('discover.distance', {count:formatUiNumber(km,locale,{maximumFractionDigits:1})})}
          </small>}
        </span>
      </Link>
      {saveButton(p)}
      {failed === p.id && <small className="w-full text-destructive" role="alert">{t('discover.placeFailure')}</small>}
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
              <h2 className="text-2xl font-bold">{p.name}</h2></div>{saveButton(p,true)}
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
        <input type="search" className="min-h-control-touch min-w-0 flex-1 bg-transparent text-base outline-none" maxLength={100} value={text}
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
          {[5,10,25,50,100].map(n => <option key={n} value={n}>{formatUiNumber(n,locale)} km</option>)}
        </select>}
      </div>
      {denied && <p role="status">{t('discover.geoOff')}</p>}
      {position && <small>{t('discover.placeDistance')}</small>}
    </header>
    {!result.data ? loading : result.data.error ? error : !visible.length ? empty : <>
      {map && <Suspense fallback={loading}><NearbyMap catalog location={visible[0]} places={visible} selected={null}
        onSelect={id => document.getElementById('place-' + id)?.focus()} onShowList={() => setMap(false)}/></Suspense>}
      <div className="grid min-w-0 gap-3 md:grid-cols-2">{visible.map(card)}</div>
    </>}
    <Attribution/>
  </section>
}
