import { useRef, useState, type ReactNode } from 'react'
import { Bookmark, ChevronLeft, ChevronRight, Globe2, MapPin } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { SearchField } from '@/shared/ui/search-field'
import { useUiLocale, useUiTranslation, formatUiDate, formatUiNumber } from '@/shared/i18n/locale'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import type { TravelPrivateState } from '../hooks/useTravelPrivate'
import { journeyEvents } from './JourneyHighlights'
import TravelCover from './TravelCover'
import { TravelPhotoOpener, type TravelMedia } from './TravelMediaViewer'
import ProfileTravelRegions from './ProfileTravelRegions'
import { cn } from '@/shared/lib/utils'
import { Dialog, DialogTrigger, DialogContent, DialogTitle } from '@/shared/ui/dialog'
import type { ProfileRequest } from '../api/profile'
import { matches } from '../utils/travelEntries'
import VisitedPlaces from './VisitedPlaces'
import JourneyPlacesAtlas from './JourneyPlacesAtlas'
import JourneySuggestions from './JourneySuggestions'
import JourneyWishlist from './JourneyWishlist'
import JourneyExplore from './JourneyExplore'
import boundaries from '../assets/travel-boundaries.json'

export function localValues(key: string): string[] {
  try {
    const values: unknown = JSON.parse(localStorage.getItem(key) ?? '[]')
    return Array.isArray(values) ? values.filter((v) => typeof v === 'string') : []
  } catch {
    return []
  }
}
export { matches } from '../utils/travelEntries'
export default function JourneyPlaces({
  passport,
  privateData,
  photosFor,
  search,
  onCheckIn,
  request,
  onOpenId,
  footprints,
  onFind,
  planAction,
}: {
  photosFor?: (destination:string)=>TravelMedia[]
  passport: TravelPassportState
  privateData: TravelPrivateState
  search: string
  request: ProfileRequest
  onOpenId?: (id: number) => void
  onCheckIn: () => void
  footprints?: ReactNode
  onFind: (name: string) => void
  planAction?: (destination: string) => ReactNode
}) {
  const t = useUiTranslation(),
    locale = useUiLocale(),
    rail = useRef<HTMLDivElement>(null)
  const saved = privateData.wishes
  const [region, setRegion] = useState(0),
    [filter, setFilter] = useState(search ? 2 : 0)
  const [localQuery, setLocalQuery] = useState('')
  const [showAll, setShowAll] = useState(Boolean(search))
  const [selectedCode, setSelectedCode] = useState<string | null>(null)
  const [pickerOpen, setPickerOpen] = useState(false)
  const [pickerQuery, setPickerQuery] = useState('')
  const visits = journeyEvents(passport, locale)
  const names = new Intl.DisplayNames([locale], { type: 'region' })
  const seen = new Map(visits.map((v) => [v.code, v]))
  const list = new Map(visits.map((v) => [v.code, { code: v.code, label: v.label, world: v.world }]))
  for (const p of passport.catalog?.provinces ?? [])
    list.set(p.code, { code: p.code, label: p.name, world: false })
  for (const { code } of boundaries.world)
    if (/^[A-Z]{2}$/.test(code) && code !== 'VN')
      list.set(code, { code, label: names.of(code) ?? code, world: true })
  const options = [...list.values()].filter(
    (v) => region === 0 || (region === 1 ? !v.world : v.world && v.code !== 'VN'),
  )
  const shown = options.filter(
    (v) =>
      (filter === 0 ? seen.has(v.code) : filter === 1 ? saved.includes(v.code) && !seen.has(v.code) : true) &&
      matches(v.label, search) && matches(v.label, localQuery),
  )
  const cards = filter === 0 && passport.catalog ? shown.filter(v => v.world) : shown
  const hideRail = filter === 0 && !!passport.catalog && !cards.length
  const atlasView = filter === 0 && !search
  // The full list: always for global search results, on demand in Explore.
  const allView = !atlasView && filter !== 1 && (filter === 0 || showAll || !!search)
  const counts = [options.filter(v=>seen.has(v.code)).length, options.filter(v=>saved.includes(v.code)&&!seen.has(v.code)).length, options.length]
  const detail = selectedCode ? list.get(selectedCode) : undefined
  function toggle(code: string) {
    return privateData.mutate({ kind: 'wish', code, saved: !saved.includes(code) })
  }
  const scroll = (d: number) =>
    rail.current?.scrollBy({
      left: d * (rail.current.firstElementChild?.clientWidth ?? 250) + d * 12,
      behavior: window.matchMedia('(prefers-reduced-motion: reduce)').matches ? 'instant' : 'smooth',
    })
  return (
    <div className="grid min-w-0 gap-4">
      <div role="group" aria-label={t('profile.travelPlaces')} className="flex w-fit max-w-full gap-1 overflow-x-auto [scrollbar-width:none] rounded-ui-xl border border-solid border-border-subtle bg-card p-1">
        {(['profile.travelVisited', 'profile.travelWish', 'profile.placesExplore'] as const).map((key, j) => (
          <Button key={key} variant="ghost" className={cn(filter === j && 'bg-primary text-primary-foreground hover:bg-primary hover:text-primary-foreground')} aria-pressed={filter === j} onClick={() => setFilter(j)}>
            {t(key)}{j < 2 && <span className="tabular-nums">· {formatUiNumber(counts[j],locale)}</span>}
          </Button>
        ))}
      </div>
      {atlasView && <JourneyPlacesAtlas passport={passport} privateData={privateData} photosFor={photosFor} onCheckIn={onCheckIn} onFind={onFind} planAction={planAction} />}
      {atlasView && !!passport.catalog && <JourneySuggestions visited={new Set(seen.keys())} privateData={privateData} onOpen={setSelectedCode} />}
      {atlasView && footprints}
      {filter === 1 && <JourneyWishlist places={saved.filter(code => !seen.has(code)).map(code => ({ code, label: list.get(code)?.label ?? code }))} visited={new Set(seen.keys())} privateData={privateData} onOpen={setSelectedCode} planAction={planAction}
        onExplore={() => setFilter(2)} onSave={() => { setPickerQuery(''); setPickerOpen(true) }} />}
      {filter === 2 && <>
        <JourneyExplore visited={new Set(seen.keys())} privateData={privateData} onOpen={setSelectedCode} planAction={planAction} />
        <Button variant="outline" className="justify-self-center" aria-expanded={showAll} onClick={() => setShowAll(value => !value)}>{t('profile.previewAllDestinations')}</Button>
      </>}
      {allView && <>
      <div className="flex flex-wrap items-center justify-between gap-2 rounded-ui-xl border border-solid border-border-subtle bg-card p-3">
        <div className="flex flex-wrap gap-1">
          {(['profile.travelFilterAll', 'profile.travelMapVietnam', 'profile.travelAbroad'] as const).map(
            (key, j) => (
              <Button
                key={key}
                variant={region === j ? 'secondary' : 'ghost'}
                aria-pressed={region === j}
                onClick={() => setRegion(j)}
              >
                {t(key)}
              </Button>
            ),
          )}
        </div>
        <span className="me-auto text-ui-label font-semibold text-primary">{formatUiNumber(counts[0],locale)} / {formatUiNumber(counts[2],locale)} {t('profile.previewDestinations')}</span>
        <Button onClick={()=>{setPickerQuery('');setPickerOpen(true)}}><Bookmark />{t('profile.previewSavePlace')}</Button>
        <Dialog>
          <DialogTrigger asChild>
            <Button variant="outline">
              <Globe2 />
              {t('profile.footprint')}
            </Button>
          </DialogTrigger>
          <DialogContent className="max-w-6xl pt-14" aria-describedby={undefined}>
            <DialogTitle className="sr-only">{t('profile.footprint')}</DialogTitle>
            <ProfileTravelRegions passport={passport} layout="places" />
          </DialogContent>
        </Dialog>
      </div>
      <div className="flex flex-wrap items-center justify-between gap-3">
        {!search && <div className="w-full @min-[740px]:w-64"><SearchField aria-label={t('profile.previewFindDestinations')} placeholder={t('profile.previewFindDestinations')} value={localQuery} onValueChange={value=>{setLocalQuery(value);if(value.trim())setFilter(2)}}/></div>}
      </div>
      {onOpenId && <VisitedPlaces request={request} onOpenId={onOpenId} passport={passport} region={region} search={localQuery || search} onCheckIn={onCheckIn}/>}
      {!hideRail && <div className="flex items-center justify-between gap-2">
        <h3 className="m-0 text-ui-section font-bold">{t(filter===0?'profile.footprint':'profile.previewAllDestinations')}</h3>
        <div className="flex">
          <Button
            variant="ghost"
            size="icon"
            aria-label={t('profile.travelPreviousPlaces')}
            onClick={() => scroll(-1)}
          >
            <ChevronLeft />
          </Button>
          <Button variant="ghost" size="icon" aria-label={t('profile.travelNextPlaces')} onClick={() => scroll(1)}>
            <ChevronRight />
          </Button>
        </div>
      </div>}
      </>}
      {privateData.loading && <p role="status">{t('common.loading')}</p>}
      {allView && <small className="text-muted-foreground">{t('profile.travelWish')} · {t('profile.passportPrivate')}</small>}
      {allView && !hideRail && <div
        key={region + ':' + filter + ':' + search + ':' + localQuery}
        ref={rail}
        className="grid min-w-0 snap-x snap-mandatory auto-cols-[85%] grid-flow-col gap-3 overflow-x-auto pb-3 @places-pair:auto-cols-[calc(50%-6px)] @places-trio:auto-cols-[calc((100%-24px)/3)]"
      >
        {cards.map(({ code, label, world }) => {
          const visit = seen.get(code),
            savedHere = saved.includes(code)
          const placePhotos = photosFor?.(label) ?? []
          return (
            <article
              key={code}
              className="relative min-w-0 snap-start overflow-hidden rounded-ui-xl border border-solid border-border-subtle bg-card"
            >
              <div className="relative isolate flex min-h-60 items-end p-4 text-white">
                <TravelCover dark src={placePhotos[0]?.url} destination={label} className="absolute inset-0 -z-20 size-full" />
                <div className="absolute inset-0 -z-10 bg-linear-to-t from-black/80 to-transparent" />
                <div>
                  <h3 className="m-0 text-xl font-bold"><button type="button" className="cursor-pointer border-0 bg-transparent p-0 text-start text-inherit font-inherit after:absolute after:inset-0 after:content-['']" onClick={()=>setSelectedCode(code)}>{label}</button></h3>
                  <span className="flex items-center gap-2 text-ui-caption">
                    {world ? <Globe2 size={15} /> : <MapPin size={15} />}
                    {t(world ? 'profile.travelMapWorld' : 'profile.travelMapVietnam')}
                  </span>
                </div>
                <TravelPhotoOpener items={placePhotos} className="absolute start-3 top-3 z-20" />
                {!visit && (
                  <Button
                    variant="secondary"
                    size="icon"
                    className="absolute end-3 top-3 z-10 rounded-full text-primary"
                    aria-label={t('profile.travelWish') + ' · ' + label}
                    aria-pressed={savedHere}
                    disabled={!privateData.writable}
                    onClick={() => toggle(code)}
                  >
                    <Bookmark className={cn(savedHere && 'fill-current')} />
                  </Button>
                )}
              </div>
              <div className="flex min-h-16 flex-wrap items-center justify-between gap-2 px-4 py-2 text-ui-caption text-muted-foreground">
                {visit && Number.isFinite(Date.parse(visit.firstVisitedAt))
                  ? t('profile.travelFirstRecorded', {
                      date: formatUiDate(visit.firstVisitedAt, locale, { dateStyle: 'medium' }),
                    })
                  : t(savedHere ? 'profile.travelSavedHere' : 'profile.travelMapNotRecorded')}
                <Button size="sm" variant="ghost" className="text-primary" onClick={onCheckIn}>
                  {t('profile.travelCheckIn')}
                </Button>
              </div>
            </article>
          )
        })}
      </div>}
      <Dialog open={pickerOpen} onOpenChange={setPickerOpen}>
        <DialogContent><DialogTitle>{t('profile.travelWish')}</DialogTitle>
          <SearchField aria-label={t('profile.travelSearch')} placeholder={t('profile.travelSearch')} value={pickerQuery} onValueChange={setPickerQuery}/>
          <div className="grid max-h-[55dvh] gap-2 overflow-y-auto">
            {[...list.values()].filter(v=>!seen.has(v.code)&&!saved.includes(v.code)&&matches(v.label,pickerQuery)).map(v=><Button key={v.code} variant="outline" className="justify-start" disabled={!privateData.writable} onClick={async ()=>{if(await toggle(v.code)){setRegion(0);setFilter(1);setLocalQuery('');setPickerOpen(false)}}}><MapPin/><span className="truncate">{v.label}</span></Button>)}
          </div>
          {privateData.error&&<p role="alert">{t('profile.travelSaveError')}</p>}
        </DialogContent>
      </Dialog>
      <Dialog open={Boolean(detail)} onOpenChange={v=>{if(!v)setSelectedCode(null)}}>
        {detail&&<DialogContent><DialogTitle>{detail.label}</DialogTitle>
          <div className="relative">
            <TravelCover src={photosFor?.(detail.label)[0]?.url} destination={detail.label} className="aspect-video w-full rounded-ui-lg"/>
            <TravelPhotoOpener modal items={photosFor?.(detail.label) ?? []} className="absolute inset-0 size-full" icon={false} />
          </div>
          <p className="text-muted-foreground">{t(seen.has(detail.code)?'profile.travelVisited':saved.includes(detail.code)?'profile.travelSavedHere':'profile.travelMapNotRecorded')}</p>
          <div className="flex flex-wrap gap-2">{!seen.has(detail.code)&&<Button variant="outline" aria-pressed={saved.includes(detail.code)} disabled={!privateData.writable} onClick={()=>toggle(detail.code)}><Bookmark/>{t('profile.travelWish')}</Button>}<Button onClick={()=>{setSelectedCode(null);onCheckIn()}}><MapPin/>{t('profile.travelCheckIn')}</Button></div>
          {privateData.error&&<p role="alert">{t('profile.travelSaveError')}</p>}
        </DialogContent>}
      </Dialog>
      {(allView || filter === 0) && !shown.length && !privateData.loading && !privateData.error && (
        <div className="grid justify-items-center gap-2 rounded-ui-xl bg-card p-6">
          <span>{t('profile.travelNoResults')}</span>
          <Button
            variant="outline"
            onClick={() => {
              setRegion(0)
              setFilter(2)
              setLocalQuery('')
            }}
          >
            {t('profile.travelViewAll')}
          </Button>
        </div>
      )}
    </div>
  )
}
