import { Button } from '@/shared/ui/button'
import DiscoverSearch from './DiscoverSearch'
import DiscoverLoading from './DiscoverLoading'
import { type UiCopyKey, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { lazy, Suspense, useEffect, useMemo, useRef, useState } from 'react'
import { MapPin, Users, Search, RefreshCw, Navigation, List, Map as MapIcon, ShieldCheck } from 'lucide-react'
const NearbyMap = lazy(() => import('./NearbyMap'))
import { loadNearbyPlaces, type NearbyPlace, type NearbyPlaceCategory } from '../lib/nearbyPlaces'
import { getCurrentPositionSmart, geolocationErrorMessage } from '../lib/geolocation'
import { useScopedState } from '../../../shared/hooks/useScopedState'
import { ErrorBoundary } from '../../../shared/ui/ErrorBoundary'

export type NearbyUser = {
  id: number
  username: string
  displayName: string
  online: boolean
  distanceKm?: number
  nearbyActive?: boolean
  locationUpdatedAt?: string
}

type Props = {
  query: string
  headerSearch?: boolean
  onQueryChange: (value: string) => void
  users: NearbyUser[]
  peopleBusy: boolean
  peopleScanning: boolean
  peopleError?: string
  peopleActive: boolean
  peopleRadiusKm: number
  resultRadiusKm: number
  onPeopleRadiusChange: (radius: number) => void
  onScanPeople: () => Promise<void> | void
  onStopPeople: () => Promise<void> | void
  friendActionBusy: number | null
  onFriendAction: (user: NearbyUser) => Promise<void> | void
  getFriendActionLabel: (user: NearbyUser) => string
}

const categories: { id: NearbyPlaceCategory; label: UiCopyKey }[] = [
  { id: 'all', label: 'common.all' }, { id: 'food', label: 'discover.food' }, { id: 'cafe', label: 'discover.cafe' },
  { id: 'services', label: 'discover.services' }, { id: 'stay', label: 'discover.stay' }, { id: 'health', label: 'discover.health' },
  { id: 'education', label: 'discover.education' }, { id: 'shopping', label: 'discover.shopping' },
]
const noPlaces: NearbyPlace[] = []
export default function NearbyExplorer({
  query, headerSearch = false, onQueryChange, users, peopleBusy, peopleScanning, peopleError, peopleActive, peopleRadiusKm, resultRadiusKm,
  onPeopleRadiusChange, onScanPeople, onStopPeople, friendActionBusy, onFriendAction, getFriendActionLabel,
}: Props) {
  const trUi = useUiTranslation()
  const locale = useUiLocale()
  function distance(value?: number) {
    if (value === undefined || !Number.isFinite(value)) return trUi('discover.unknownDistance')
    return value < 1 ? `${Math.max(1, Math.round(value * 100)) * 10} m` : `${value.toLocaleString(locale, { maximumFractionDigits: 1 })} km`
  }

  const [mode, setMode] = useState<'people' | 'places'>('people')
  const [view, setView] = useState<'list' | 'map'>('map')
  const placeList=useRef<HTMLDivElement>(null)
  const mapArea=useRef<HTMLDivElement>(null)
  const listViewButton = useRef<HTMLButtonElement>(null)
  const shouldFocusListView = useRef(false)
  useEffect(() => {
    if (view !== 'list' || !shouldFocusListView.current) return
    shouldFocusListView.current = false
    listViewButton.current?.focus()
  }, [view])
  const [category, setCategory] = useState<NearbyPlaceCategory>('all')
  const [radius, setRadius] = useState(1)
  const [location, setLocation] = useState<{ latitude: number; longitude: number } | null>(null)
  const [locating, setLocating] = useState(false)
  const locationRevision = useRef(0)
  const locatingFlight = useRef(false)
  useEffect(() => () => { ++locationRevision.current; locatingFlight.current = false }, [])
  const [locationError, setLocationError] = useState('')
  const [reload, setReload] = useState(0)
  // Results belong to one set of search criteria; a retry with the same criteria keeps them on screen.
  const criteria = location ? `${location.latitude}:${location.longitude}:${radius}:${category}` : null
  const [places, setPlaces] = useScopedState<NearbyPlace[]>(criteria, noPlaces)
  const [selected, setSelected] = useScopedState<string | null>(criteria, null)
  // null while the current request is in flight, then '' or its error message.
  const requestKey = mode === 'places' && location ? `${criteria}:${reload}` : null
  const [result, setResult] = useScopedState<string | null>(requestKey, null)
  const loading = requestKey !== null && result === null
  const error = result ?? ''
  const normalized = query.trim().replace(/^@/, '').toLocaleLowerCase('vi-VN')
  const visibleUsers = useMemo(() => users.filter((user) =>
    `${user.displayName} ${user.username}`.toLocaleLowerCase('vi-VN').includes(normalized))
    .sort((a, b) => (a.distanceKm ?? Infinity) - (b.distanceKm ?? Infinity)), [users, normalized])
  const visiblePlaces = useMemo(() => places.filter((place) =>
    `${place.name} ${place.address || ''}`.toLocaleLowerCase('vi-VN').includes(normalized)), [places, normalized])
  const visibleSelected = visiblePlaces.some(place => place.id === selected) ? selected : null
  function selectMarker(id:string) {
    setSelected(id)
    const list=placeList.current
    const row=list?.children[visiblePlaces.findIndex(place=>place.id===id)]
    if(!list || !row)return
    const top=row.getBoundingClientRect().top-list.getBoundingClientRect().top
    list.scrollTop+=top-(list.clientHeight-row.clientHeight)/2
  }
  const busy = mode === 'people' ? peopleBusy || peopleScanning : loading || locating
  const count = mode === 'people' ? visibleUsers.length : visiblePlaces.length

  useEffect(() => {
    if (mode !== 'places' || !location) return
    const controller = new AbortController()
    loadNearbyPlaces({ ...location, radiusKm: radius, category, signal: controller.signal })
      .then((items) => { if (!controller.signal.aborted) { setPlaces(items); setResult('') } })
      .catch((reason) => { if (!controller.signal.aborted) setResult(reason instanceof Error ? reason.message : 'Không tải được địa điểm.') })
    return () => controller.abort()
  }, [location, category, radius, reload, mode, setPlaces, setResult])

  async function locate() {
    if (locatingFlight.current) return
    locatingFlight.current = true
    const revision = ++locationRevision.current
    setLocating(true); setLocationError('')
    try {
      const position = await getCurrentPositionSmart()
      if (revision === locationRevision.current) setLocation({ latitude: position.coords.latitude, longitude: position.coords.longitude })
    } catch (error) {
      const message = await geolocationErrorMessage(error, trUi)
      if (revision === locationRevision.current) setLocationError(message)
    } finally {
      if (revision === locationRevision.current) {
        locatingFlight.current = false
        setLocating(false)
      }
    }
  }

  async function scan() {
    await onScanPeople()
  }

  function showListAfterMapFailure() {
    shouldFocusListView.current = true
    setView('list')
  }

  function directions(place: NearbyPlace) {
    const from = location ? `${location.latitude},${location.longitude};` : ''
    window.open(`https://www.openstreetmap.org/directions?engine=fossgis_osrm_car&route=${encodeURIComponent(`${from}${place.latitude},${place.longitude}`)}`, '_blank', 'noopener,noreferrer')
  }

  return <section className="nearby-explorer rounded-ui-lg border border-border text-foreground! [&_.nearby-empty]:text-muted-foreground! [&_.nearby-empty_h2]:text-foreground! [&_.nearby-privacy]:text-muted-foreground!" aria-label={trUi("common.ui.exploreNearby")}>
    <header className="nearby-heading">
      <h1>{trUi('discover.nearTitle')}</h1>
      {mode === 'people' && <label className="nearby-visibility">
        <span>{trUi("common.show")}</span><input type="checkbox" role="switch" className="checked:bg-primary! motion-reduce:before:transition-none!" aria-describedby="nearby-visibility-hint" aria-label={trUi("common.ui.showNearby")} checked={peopleActive} disabled={busy} onChange={() => void (peopleActive ? onStopPeople() : scan())} />
      </label>}
    </header>
    <div role="group" className="mt-2 grid grid-cols-2 gap-1 rounded-ui-lg bg-muted p-1" aria-label={trUi("search.resultType")}>
      <button type="button" className="min-w-0 rounded-ui-md border-0 bg-transparent px-2 text-ui-label text-muted-foreground transition-colors aria-pressed:bg-card aria-pressed:font-semibold aria-pressed:text-primary aria-pressed:shadow-ui-sm motion-reduce:transition-none" aria-pressed={mode === 'people'} onClick={() => { setMode('people'); onQueryChange('') }}><Users size={18} />{trUi('discover.peopleAround')}</button>
      <button type="button" className="min-w-0 rounded-ui-md border-0 bg-transparent px-2 text-ui-label text-muted-foreground transition-colors aria-pressed:bg-card aria-pressed:font-semibold aria-pressed:text-primary aria-pressed:shadow-ui-sm motion-reduce:transition-none" aria-pressed={mode === 'places'} onClick={() => { setMode('places'); onQueryChange('') }}><MapPin size={18} />{trUi('discover.places')}</button>
    </div>
    <div className="nearby-toolbar">
      {!headerSearch && <DiscoverSearch label={mode==='people'?'common.ui.findNearbyPeople':'common.ui.findPlaces'} placeholder={mode==='people'?'common.ui.nameUsername':'common.ui.placeAddress'} value={query} onChange={onQueryChange}/>}
      <label className="shrink-0"><select className="min-h-control-touch rounded-ui-md border border-border bg-card px-2 text-foreground" aria-label={trUi("discover.searchRadius")} title={trUi("discover.searchRadius")} value={mode === 'people' ? peopleRadiusKm : radius} disabled={mode === 'people' ? busy : locating} onChange={(event) => mode === 'people' ? onPeopleRadiusChange(Number(event.target.value)) : setRadius(Number(event.target.value))}>
        {(mode === 'people' ? [1, 5, 10, 25, 50] : [0.5, 1, 3, 5]).map((value) => <option key={value} value={value}>{value < 1 ? '500 m' : `${value} km`}</option>)}
      </select></label>
      <button className="nearby-refresh rounded-ui-md! border-border! text-primary!" disabled={busy || (mode === 'people' && !peopleActive)} title={trUi("discover.searchAgain")} aria-label={trUi("discover.searchAgain")} onClick={() => void (mode === 'people' ? scan() : location ? setReload((value) => value + 1) : locate())}><RefreshCw size={19} /></button>
    </div>
    {mode === 'places' && <div role="group" className="nearby-categories [&>button]:min-h-control-touch [&>button]:rounded-full! [&>button]:border-border! [&>button]:text-foreground! [&>button[aria-pressed=true]]:border-primary! [&>button[aria-pressed=true]]:bg-secondary! [&>button[aria-pressed=true]]:text-primary!" aria-label={trUi("common.ui.placeType")}>{categories.map((item) =>
      <button key={item.id} aria-pressed={category === item.id} onClick={() => setCategory(item.id)}>{trUi(item.label)}</button>)}</div>}
    <p id="nearby-visibility-hint" className="nearby-privacy"><ShieldCheck size={16} />{trUi(mode === 'people' ? 'discover.shareHint' : 'discover.localOnly')}</p>
    {mode === 'people' && peopleScanning && <p role="status" aria-live="polite" aria-busy="true">{trUi('discover.scanProgress')}</p>}
    {mode === 'people' && peopleError && <div className="nearby-error" role="alert">{peopleError}<button type="button" disabled={busy} onClick={() => void scan()}>{trUi("common.retry")}</button></div>}
    {locating && mode === 'places' && <p role="status" aria-live="polite" aria-busy="true">{trUi("discover.locating")}</p>}
    {loading && mode === 'places' && <p role="status" aria-live="polite" aria-busy="true">{trUi('discover.placeProgress')}</p>}
    {locationError && mode === 'places' && <p className="nearby-error" role="alert">{locationError}</p>}
    {error && mode === 'places' && <div className="nearby-error" role="alert">{error}<button type="button" disabled={loading} onClick={() => setReload((value) => value + 1)}>{trUi("common.retry")}</button></div>}
    <div className="nearby-results-heading">
      <strong>{trUi(mode === 'people' ? 'discover.peopleResults' : 'discover.placeResults', { count })}</strong>
      {mode === 'people' ? <span>{users.length ? trUi('discover.byDistance', { count:resultRadiusKm }) : ''}</span> : <div className="nearby-view [&>button]:rounded-ui-md! [&>button]:border-border! [&>button]:text-foreground! [&>button[aria-pressed=true]]:bg-secondary! [&>button[aria-pressed=true]]:text-primary!">
        <button ref={listViewButton} title={trUi("common.list")} aria-label={trUi("common.list")} aria-pressed={view === 'list'} onClick={() => setView('list')}><List size={18} /></button>
        <button title={trUi("discover.map")} aria-label={trUi("discover.map")} aria-pressed={view === 'map'} onClick={() => setView('map')}><MapIcon size={18} /></button>
      </div>}
    </div>
    {mode === 'people' && users.length > 0 && resultRadiusKm !== peopleRadiusKm && <p className="nearby-privacy">{trUi('discover.changedRadius')}</p>}
    {mode === 'people' ? <div className="nearby-people-list">
      {!count && !busy && !peopleError && <div className="nearby-empty">
        <Users size={36} /><h2>{normalized ? trUi("discover.noMatch") : peopleActive ? trUi('discover.nobody') : trUi('discover.peopleAround')}</h2>
        {(normalized || peopleActive) && <p>{trUi(normalized ? 'discover.trySearch' : 'discover.widen')}</p>}
        <Button className="h-auto min-h-control-touch whitespace-normal px-4 py-2 text-primary-foreground!" onClick={() => normalized ? onQueryChange('') : void scan()}>{normalized ? trUi("common.clearSearch") : peopleActive ? trUi("discover.searchAgain") : trUi('discover.shareAction')}</Button>
      </div>}
      {visibleUsers.map((user) => <article className="nearby-person" key={user.id}>
        <div className="nearby-avatar" aria-hidden="true">{(user.displayName || user.username).trim().split(/\s+/).slice(-2).map((part) => part[0]).join('').toUpperCase()}</div>
        <div className="nearby-person-copy"><strong>{user.displayName || user.username}</strong><span>@{user.username}</span><small><MapPin size={13} />{distance(user.distanceKm)}<i className={user.online ? 'online' : ''} />{user.online ? trUi("profile.active") : trUi("common.offline")}</small></div>
        <Button variant="secondary" className="h-auto min-h-control-touch max-w-1/2 whitespace-normal px-3 text-primary" disabled={friendActionBusy === user.id || getFriendActionLabel(user) === 'Đã gửi'} onClick={() => void onFriendAction(user)}>{getFriendActionLabel(user)}</Button>
      </article>)}
    </div> : <>
      {!location && !busy && <div className="nearby-empty"><MapPin size={36} /><h2>{trUi('discover.nearLocations')}</h2><Button className="h-auto min-h-control-touch whitespace-normal px-4 py-2 text-primary-foreground!" onClick={() => void locate()}>{trUi('discover.useGps')}</Button></div>}
      {location && <div ref={mapArea} className={`nearby-place-content${view === 'map' ? ' map-view' : ''}`}>
      {view === 'map' && <ErrorBoundary fallback={() => <div className="nearby-map nearby-map-fallback"><div className="nearby-map-error" role="alert">{trUi('discover.mapUnavailable')}<button type="button" onClick={showListAfterMapFailure}>{trUi("discover.listView")}</button></div></div>}><Suspense fallback={<DiscoverLoading layout="map" label={trUi('discover.loadingMap')}/>}><NearbyMap location={location} places={visiblePlaces} selected={visibleSelected} onSelect={selectMarker} onShowList={showListAfterMapFailure} /></Suspense></ErrorBoundary>}
      <div ref={placeList} className="nearby-place-list" aria-label={trUi("common.ui.placeResults")}>
      {location && !busy && !error && !count && <div className="nearby-empty"><Search size={30} /><h2>{normalized ? trUi("discover.noMatch") : trUi('discover.noLocationMatches')}</h2><p>{trUi(normalized ? 'discover.trySearch' : 'discover.widen')}</p>{normalized && <button type="button" className="nearby-primary" onClick={() => onQueryChange('')}>{trUi("common.clearSearch")}</button>}</div>}
      {visiblePlaces.map((place, index) => <article key={place.id} className={`nearby-place-row${place.id === visibleSelected ? ' selected bg-secondary!' : ''}`}>
        <button className="nearby-place-number size-control-touch! rounded-ui-md! bg-secondary! text-primary! aria-pressed:bg-primary! aria-pressed:text-primary-foreground!" aria-label={trUi("common.ui.viewOnMap", { v1: String(place.name) })} aria-pressed={place.id === visibleSelected} onClick={() => { setSelected(place.id); setView('map')
          window.requestAnimationFrame?.(()=>mapArea.current?.querySelector('.nearby-map')?.scrollIntoView?.({block:'nearest'})) }}>{index + 1}</button>
        <div><strong>{place.name}</strong><span>{trUi(categories.find((item) => item.id === place.category)?.label ?? 'discover.places')} · {distance(place.distanceKm)}</span>{place.address && <small>{place.address}</small>}{place.openingHours && <small>{place.openingHours}</small>}</div>
        <button className="nearby-route rounded-ui-md! border-border! text-primary!" title={trUi("common.ui.directionsTo", { v1: String(place.name) })} aria-label={trUi("common.ui.directionsTo", { v1: String(place.name) })} onClick={() => directions(place)}><Navigation size={19} /></button>
      </article>)}</div>
      </div>}
      {location && view === 'list' && <p className="nearby-source">© OpenStreetMap</p>}
    </>}
  </section>
}
