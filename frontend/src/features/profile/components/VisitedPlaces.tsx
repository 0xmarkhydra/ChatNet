import { useState } from 'react'
import { ArrowUpRight, CalendarDays, ChevronDown, MapPin, Navigation, Search } from 'lucide-react'
import { formatUiDate, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogTitle, DialogTrigger } from '@/shared/ui/dialog'
import type { ProfileRequest } from '../api/profile'
import type { Visit } from '../api/visitedPlaces'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import { useVisitedPlaces } from '../hooks/useVisitedPlaces'
import { parsePostExtras } from '../../feed'
import { splitPlaceLabel, matches } from '../utils/travelEntries'
import TravelCover from './TravelCover'

type Actions = {request: ProfileRequest; onOpenId: (id:number) => void}
type Props = Actions & {
  passport: TravelPassportState
  region: number
  search: string
  onCheckIn: () => void
}

function PageControl({page, history = false}: {page: ReturnType<typeof useVisitedPlaces>; history?: boolean}) {
  const t = useUiTranslation()
  if (page.status === 'loading') return <p role="status" className="text-ui-label text-muted-foreground">{t('common.loading')}</p>
  if (page.status === 'error') return <div role="alert" className="flex flex-wrap items-center gap-2 text-ui-label">
    {t('profile.travelUnavailable')}<Button variant="outline" onClick={page.next}>{t('common.retry')}</Button>
  </div>
  if (!page.more) return null
  return <Button variant="outline" className="justify-self-center" onClick={page.next}>
    <ChevronDown size={16}/>{t(history ? 'profile.loadOlderPosts' : 'profile.visitMore')}
  </Button>
}

function History({request,onOpenId,at}: Actions & {at:number}) {
  const page = useVisitedPlaces(request, at)
  const locale = useUiLocale()
  const t = useUiTranslation()
  return <div className="grid min-w-0 gap-4 overflow-y-auto overscroll-contain pe-1">
    {page.items.map(visit => {
      const caption = parsePostExtras(visit.content ?? '').caption
      return <article key={visit.postId} className="grid min-w-0 gap-2 border-0 border-b border-solid border-border-subtle pb-3">
        <div className="flex flex-wrap items-center justify-between gap-1">
          <time className="inline-flex items-center gap-2 text-ui-label text-muted-foreground" dateTime={visit.createdAt}>
            <CalendarDays size={15}/>{formatUiDate(visit.createdAt,locale,{dateStyle:'medium',timeStyle:'short'})}
          </time>
          <Button variant="ghost" size="sm" className="text-primary" onClick={() => onOpenId(visit.postId)}>
            {t('profile.travelOpenPost')}<ArrowUpRight size={16}/>
          </Button>
        </div>
        {caption && <p className="m-0 line-clamp-4 whitespace-pre-wrap text-ui-body wrap-anywhere">{caption}</p>}
        {visit.media.length > 0 && <div className="flex min-w-0 snap-x gap-2 overflow-x-auto">
          {visit.media.map((media,i) => media.kind === 'image'
            ? <img key={i} src={media.url} alt={visit.label} loading="lazy" decoding="async" className="max-h-72 max-w-full shrink-0 snap-start rounded-ui-md object-contain"/>
            : <video key={i} controls playsInline preload="none" src={media.url} aria-label={visit.label} className="max-h-72 max-w-full shrink-0 snap-start rounded-ui-md"/>)}
        </div>}
      </article>
    })}
    {page.status === 'ready' && !page.items.length && <p>{t('profile.travelNoResults')}</p>}
    <PageControl page={page} history/>
  </div>
}

function Spot({place,area,province,request,onOpenId}: Actions & {place: Visit; area:string; province:string}) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const [open, setOpen] = useState(false)
  const { name, address } = splitPlaceLabel(place.label)
  return <Dialog open={open} onOpenChange={setOpen}>
    <DialogTrigger asChild>
      <button type="button" className="group min-w-0 cursor-pointer overflow-hidden rounded-ui-xl border border-solid border-border-subtle bg-card p-0 text-start text-foreground hover:border-primary focus-visible:outline-2 focus-visible:outline-primary">
        <span className="relative isolate flex aspect-[16/9] items-start justify-between overflow-hidden bg-gradient-to-br from-accent via-secondary to-primary/20 p-3">
          <TravelCover dark src={place.media[0]?.url} destination={province ? `${name}, ${province}` : name}
            className="absolute inset-0 -z-10 size-full motion-safe:transition-transform group-hover:scale-105" />
          <span className="rounded-full bg-card/95 px-2.5 py-1 text-ui-caption font-semibold text-foreground">
            {t('profile.visitCount',{count:place.visits})}
          </span>
          <span className="grid size-7 place-items-center rounded-full bg-card/95 text-primary"><ArrowUpRight size={16}/></span>
        </span>
        <span className="grid gap-1 p-3">
          <strong className="truncate text-ui-section" title={place.label}>{name}</strong>
          {address && <span className="truncate text-ui-caption text-muted-foreground">{address}</span>}
          <span className="flex min-w-0 items-center gap-1 text-ui-caption text-muted-foreground">
            <MapPin size={14} className="shrink-0"/><span className="truncate">{area}</span>
          </span>
          <time className="text-ui-caption text-muted-foreground" dateTime={place.createdAt}>{formatUiDate(place.createdAt,locale,{dateStyle:'medium'})}</time>
        </span>
      </button>
    </DialogTrigger>
    <DialogContent className="grid max-h-[85dvh] max-w-2xl grid-rows-[auto_1fr] overflow-hidden" aria-describedby={undefined}>
      <div className="min-w-0 pe-8">
        <DialogTitle className="wrap-anywhere">{place.label}</DialogTitle>
        <span className="text-ui-caption text-muted-foreground">{area} · {t('profile.visitHistory')}</span>
      </div>
      {open && <History at={place.postId} request={request} onOpenId={id => {setOpen(false); onOpenId(id)}}/>}
    </DialogContent>
  </Dialog>
}

export default function VisitedPlaces({request,onOpenId,passport,region,search,onCheckIn}:Props) {
  const recent = useVisitedPlaces(request)
  const locale = useUiLocale()
  const t = useUiTranslation()
  const [text,setText] = useState('')
  const [area,setArea] = useState('')
  const term = (search || text).trim().replace(/\s+/g, ' ').slice(0,120)
  const remoteTerm = recent.more && term ? term : null
  const results = useVisitedPlaces(request, undefined, remoteTerm)
  const page = remoteTerm ? results : recent
  const provinces = new Map(passport.catalog?.provinces.map(p => [p.code,p.name]))
  const countries = new Intl.DisplayNames([locale],{type:'region'})
  const choices = new Map<string,string>()
  const spots = page.items.filter(p => region === 0 || (region === 1 ? p.country === 'VN' : !!p.country && p.country !== 'VN')).map(place => {
    const country = place.country ? countries.of(place.country) ?? place.country : t('profile.visitUnknown')
    const province = place.province ? provinces.get(place.province) ?? place.province : ''
    const label = province ? country + ' › ' + province : country
    choices.set(place.country || '?',country)
    if (province) choices.set(place.province,label)
    return {place,label,province}
  })
  const selected = choices.has(area) ? area : ''
  const visible = spots.filter(({place,label}) =>
    (!selected || (place.country || '?') === selected || place.province === selected) &&
    (remoteTerm || matches(place.label + ' ' + label, term)))
  return <section className="grid min-w-0 gap-3">
    <div className="flex flex-wrap items-center justify-between gap-2">
      <h2 className="m-0 flex items-center gap-2 text-ui-section font-bold">
        <Navigation size={18} className="text-primary"/>{t('profile.visitPlaces')}
      </h2>
      <small className="text-muted-foreground">{t('profile.passportPrivate')}</small>
    </div>
    {!!recent.items.length && <div className="flex min-w-0 flex-wrap gap-2">
      {!search && <label className="flex min-h-control-touch min-w-0 flex-1 basis-44 items-center gap-2 rounded-ui-md bg-card px-3 focus-within:ring-2 focus-within:ring-primary">
        <Search size={16} className="shrink-0 text-muted-foreground"/>
        <input type="search" maxLength={120} value={text} onChange={e=>setText(e.target.value)} aria-label={t('profile.visitFind')} placeholder={t('profile.visitFind')}
          className="min-w-0 flex-1 border-0 bg-transparent text-base text-foreground outline-none"/>
      </label>}
      <select aria-label={t('profile.visitAll')} value={selected} onChange={e=>setArea(e.target.value)}
        className="min-h-control-touch max-w-full rounded-ui-md border border-solid border-border-subtle bg-card px-3 text-ui-label text-foreground">
        <option value="">{t('profile.visitAll')}</option>
        {[...choices].sort((a,b)=>a[1].localeCompare(b[1],locale)).map(([key,name])=><option key={key} value={key}>{name}</option>)}
      </select>
    </div>}
    {visible.length > 0 && <div className="grid min-w-0 gap-3 @min-[470px]:grid-cols-2 @min-[810px]:grid-cols-3">
      {visible.map(({place,label,province})=><Spot key={place.postId} place={place} area={label} province={province} request={request} onOpenId={onOpenId}/>)}
    </div>}
    {!visible.length && page.status === 'ready' && !page.more && <div className="flex flex-wrap items-center justify-between gap-2 rounded-ui-lg bg-card p-4 text-ui-label">
      {t(recent.items.length ? 'profile.travelNoResults' : 'profile.visitEmpty')}
      {!recent.items.length && <Button onClick={onCheckIn}>{t('profile.travelCheckIn')}</Button>}
    </div>}
    <PageControl page={page}/>
  </section>
}
