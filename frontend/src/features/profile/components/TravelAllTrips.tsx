import { Link } from 'react-router-dom'
import { placeUrl } from '@/shared/api/places'
import { Fragment, useEffect, useState } from 'react'
import { ArrowLeft, CalendarDays, ChevronLeft, ChevronRight, Images, MapPin, Pencil, Plane, Plus } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { formatUiDate, formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import type { TravelTrip } from '../api/travelPassport'
import { useTravelTripPages } from '../hooks/useTravelTripPages'
import type { ProfileRequest } from '../api/profile'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import JourneyTripTicket from './JourneyTripTicket'
import ProfileTravelCollection from './ProfileTravelCollection'
import ProfileTravelManager from './ProfileTravelManager'
import TravelCover from './TravelCover'
import { TravelPhotoOpener, type TravelMedia } from './TravelMediaViewer'
import { sortTrips, TRIPS_PER_PAGE, type TripSort } from '../utils/tripList'
import { featuredTrip } from '../utils/travelDashboard'
import { tripDays } from '../utils/travelYear'
import { splitPlaceLabel } from '../utils/travelEntries'
import { readStages } from '../api/travelResources'
import { useTravelResources } from '../hooks/useTravelResources'
import { TripStages } from './TravelResources'
import { TripRecaps, TripMembers, TripInvitations } from './TravelJournalExtras'
import type { MediaAttachment } from '@/shared/utils/media'

function TripRow({trip,request,cover,photos,open}:{trip:TravelTrip;request:ProfileRequest;cover?:string;photos:number;open:()=>void}){
 const t=useUiTranslation(),locale=useUiLocale()
 const stages=useTravelResources((signal,after)=>readStages(request,trip.id,signal,after))
 const date=(day:string,options:Intl.DateTimeFormatOptions)=>formatUiDate(day,locale,{...options,timeZone:'UTC'})
 const days=tripDays(trip.startDate,trip.endDate)
 const meta='flex items-center gap-1.5'
 return <li className="relative flex min-w-0 items-center gap-4 rounded-ui-xl border border-solid border-border-subtle bg-card p-2.5 pe-4 hover:border-primary/40">
  <TravelCover src={cover} destination={trip.destination} className="h-20 w-24 shrink-0 rounded-ui-lg @xl:h-21 @xl:w-30"/>
  <div className="grid min-w-0 flex-1 gap-1">
   <h4 className="m-0 min-w-0 text-ui-section font-bold wrap-anywhere"><button type="button" aria-label={t('profile.previewDetails')+' '+trip.title} onClick={open} className="cursor-pointer border-0 bg-transparent p-0 text-start font-inherit text-foreground after:absolute after:inset-0 after:content-['']">{trip.title}</button></h4>
   <p className="m-0 text-ui-label text-muted-foreground wrap-anywhere">{date(trip.startDate,{day:'2-digit',month:'2-digit'})} – {date(trip.endDate,{day:'2-digit',month:'2-digit',year:'numeric'})} · {splitPlaceLabel(trip.destination).name}</p>
   <div className="flex flex-wrap items-center gap-x-4 gap-y-1 text-ui-caption text-muted-foreground">
    {days>0&&<span className={meta}><CalendarDays size={14} aria-hidden="true"/>{t('profile.tripDays',{count:days})}</span>}
    {stages.error?<button type="button" onClick={stages.reload} className="relative z-10 cursor-pointer border-0 bg-transparent p-0 text-ui-caption text-primary underline">{t('common.retry')}</button>
     :!stages.loading&&<span className={meta}><MapPin size={14} aria-hidden="true"/>{t('profile.tripStops',{count:formatUiNumber(stages.items.length,locale)+(stages.cursor?'+':'')})}</span>}
    {photos>0&&<span className={meta}><Images size={14} aria-hidden="true"/>{t('profile.tripPhotos',{count:photos})}</span>}
   </div>
  </div>
  <ChevronRight size={18} aria-hidden="true" className="shrink-0"/>
 </li>
}
export default function TravelAllTrips({request,username,sessionKey,passport,upload,photosFor,initialSelection}:{initialSelection?:{id:string;day?:string};photosFor?:(destination:string,start:string,end:string)=>TravelMedia[];request:ProfileRequest;username:string;sessionKey:string;passport:TravelPassportState;upload?:(files:File[])=>Promise<MediaAttachment[]>}){
 const t=useUiTranslation(),locale=useUiLocale()
 const coverFor=(destination:string,start:string,end:string)=>photosFor?.(destination,start,end)[0]?.url
 const [today]=useState(()=>new Date().toLocaleDateString('sv'))
 const [sort,setSort]=useState<TripSort>('new'),[year,setYear]=useState(''),[page,setPage]=useState(0)
 const [selection,setSelection]=useState<{id:string;day?:string}|null>(initialSelection??null)
 const [editor,setEditor]=useState<'create'|'edit'|null>(null)
 const {trips,cursor,busy,error,retry:reload,more}=useTravelTripPages(request,username,sessionKey)
 // Sorting and paging need the whole list.
 useEffect(()=>{if(cursor&&!busy&&!error)void more()},[cursor,busy,error,more])
 const currentTrip=passport.data?.currentTrip
 const all=currentTrip&&!trips.some(trip=>trip.id===currentTrip.id)?[{...currentTrip,current:true},...trips]:trips
 const featured=featuredTrip(all,today)
 const isPast=(trip:TravelTrip)=>trip.endDate.slice(0,10)<today
 const upcoming=all.filter(trip=>!isPast(trip)&&trip.id!==featured?.id).sort((a,b)=>a.startDate.localeCompare(b.startDate))
 const past=all.filter(isPast)
 const years=[...new Set(past.map(trip=>trip.startDate.slice(0,4)))].sort().reverse()
 const activeYear=years.includes(year)?year:''
 const filtered=sortTrips(past,sort,activeYear)
 const pages=Math.max(1,Math.ceil(filtered.length/TRIPS_PER_PAGE)),current=Math.min(page,pages-1)
 const shown=filtered.slice(current*TRIPS_PER_PAGE,(current+1)*TRIPS_PER_PAGE)
 const firstNumber=Math.max(0,Math.min(current-2,pages-5))
 const number=(value:number)=>formatUiNumber(value,locale)
 const coverOf=(trip:TravelTrip)=>trip.cover?.url??coverFor(trip.destination,trip.startDate,trip.endDate)
 const row=(trip:TravelTrip)=><TripRow key={trip.id} trip={trip} request={request} cover={coverOf(trip)} photos={photosFor?.(trip.destination,trip.startDate,trip.endDate).length??0} open={()=>setSelection({id:trip.id})}/>
 const sorts=[['new','profile.tripSortNew'],['old','profile.tripSortOld'],['long','profile.tripSortLong']] as const
 const select='min-h-control-touch min-w-0 rounded-ui-md border border-solid border-border-subtle bg-card px-3 text-ui-label! text-foreground'
 const selected=all.find(trip=>trip.id===selection?.id)
 const status=(trip:TravelTrip)=>trip.current?'profile.travelOngoingTrip':isPast(trip)?'profile.travelFinished':'profile.travelPlanned'
 const date=(day:string)=>formatUiDate(day,locale,{dateStyle:'medium',timeZone:'UTC'})
 const canWrite=!!passport.data?.isOwner && !passport.busy && !passport.error
 const refresh=()=>{passport.retry();reload()}
 if (editor && (editor==='create'||selected)) return <section className="grid min-w-0 gap-4">
  <header className="flex min-w-0 items-center gap-3"><Button variant="ghost" size="icon" aria-label={t('profile.travelTrips')} onClick={()=>setEditor(null)}><ArrowLeft size={22}/></Button><h2 className="m-0 text-ui-display! font-bold">{t(editor==='create'?'profile.previewCreateTrip':'common.edit')}</h2></header>
  <ProfileTravelManager inline coverFor={coverFor} createOnOpen={editor==='create'} editTrip={editor==='edit'?selected:undefined} coverSrc={selected?coverFor?.(selected.destination,selected.startDate,selected.endDate):undefined} sessionKey={sessionKey} request={request} username={username} passport={{...passport,retry:refresh}} onFormClose={()=>setEditor(null)}/>
 </section>
 if (selected) return <section className="@container grid min-w-0 gap-4">
  <header className="flex flex-wrap items-center justify-between gap-3">
    <div className="flex min-w-0 items-center gap-3">
      <Button variant="ghost" size="icon" aria-label={t('profile.travelTrips')} onClick={()=>{setSelection(null);reload()}}><ArrowLeft size={22}/></Button>
      <h2 className="m-0 min-w-0 wrap-anywhere text-ui-display! font-bold">{selected.title}</h2>
    </div>
    <Button variant="outline" disabled={!canWrite} onClick={()=>setEditor('edit')}><Pencil size={16}/>{t('common.edit')}</Button>
  </header>
  <div className="relative h-[clamp(210px,23vw,350px)] overflow-hidden rounded-ui-xl border border-border-subtle bg-card">
    <TravelCover src={coverFor?.(selected.destination,selected.startDate,selected.endDate)} destination={selected.destination} className="absolute inset-0 size-full" />
  </div>
  <div className="grid min-w-0 items-start gap-4 @passport-spread:grid-cols-[minmax(0,1.65fr)_minmax(0,1fr)]">
    <div className="min-w-0 rounded-ui-xl border border-border-subtle bg-card p-4 sm:p-5">
      <TripStages key={selected.id+':'+(selection?.day??'')} initialDay={selection?.day??selected.startDate} request={request} trip={selected} username={username} upload={upload}/>
    </div>
    <aside className="grid min-w-0 gap-4 rounded-ui-xl border border-border-subtle bg-card p-4 sm:p-5">
    {!!selected.stops?.length && <section className="grid gap-2">
    <strong>{t('discover.privateStops')}</strong>
    {selected.stops.map(stop => <Link key={stop.id} to={placeUrl(stop.id)} className="flex min-h-control-touch items-center gap-2 rounded-ui-md bg-secondary px-3 text-primary no-underline"><MapPin size={16}/>{stop.name}</Link>)}
   </section>}
      <div className="grid gap-2">
        <span className="flex items-center gap-2 text-ui-label font-medium text-primary"><Plane size={18}/>{t(status(selected))}</span>
        <strong className="flex items-start gap-2 text-ui-body"><CalendarDays size={18} className="shrink-0"/>{date(selected.startDate)} - {date(selected.endDate)}</strong>
        <span className="flex items-start gap-2 text-ui-label text-muted-foreground"><MapPin size={16} className="shrink-0"/>{selected.destination}</span>
        <span className="text-ui-caption text-muted-foreground">{t(selected.shared?'profile.tripShared':'profile.passportPrivate')}</span>
        {selected.lookingForCompanion && <span className="text-ui-label text-primary">{t('profile.travelCompanion')}</span>}
      </div>
      <TripMembers key={'members:'+selected.id} request={request} trip={selected}/>
      <TripRecaps key={'recap:'+selected.id} request={request} trip={selected} username={username}/>
    </aside>
  </div>
 </section>
 return <section className="@container grid min-w-0 gap-4">
  <header className="flex flex-wrap items-center justify-between gap-3">
   <h2 className="m-0 text-ui-display! font-bold">{t('profile.travelTrips')}</h2>
   <Button size="lg" disabled={!canWrite} onClick={()=>setEditor('create')}><Plus/>{t('profile.previewCreateTrip')}</Button>
  </header>
  {featured&&<JourneyTripTicket key={featured.id} trip={featured} request={request} today={today} cover={coverOf(featured)} open={day=>setSelection({id:featured.id,day})}/>}
  {upcoming.length>0&&<section className="grid gap-3">
   <h3 className="m-0 text-ui-section font-bold">{t('profile.tripUpcoming',{count:upcoming.length})}</h3>
   <ul className="m-0 grid list-none gap-3 p-0">{upcoming.map(row)}</ul>
  </section>}
  {past.length>0&&<section className="grid gap-3">
   <h3 className="m-0 text-ui-section font-bold">{t('profile.tripPast',{count:past.length})}</h3>
   <div className="flex flex-wrap items-center gap-2">
    <div role="group" aria-label={t('profile.tripYear')} className="me-auto flex flex-wrap gap-2">
     {['',...years].map(value=><Button key={value} variant={activeYear===value?'default':'outline'} aria-pressed={activeYear===value} onClick={()=>{setYear(value);setPage(0)}}>{value||t('profile.travelFilterAll')}</Button>)}
    </div>
    <select aria-label={t('profile.tripSort')} value={sort} onChange={e=>{setSort(e.target.value as TripSort);setPage(0)}} className={select}>
     {sorts.map(([value,label])=><option key={value} value={value}>{t(label)}</option>)}
    </select>
   </div>
   <ul className="m-0 grid list-none gap-3 p-0">{shown.map((trip,index)=><Fragment key={trip.id}>
    {sort!=='long'&&trip.startDate.slice(0,4)!==shown[index-1]?.startDate.slice(0,4)&&<li className="text-ui-body font-bold tabular-nums">{trip.startDate.slice(0,4)}</li>}
    {row(trip)}
   </Fragment>)}</ul>
   <div className="flex flex-wrap items-center justify-between gap-3">
    <span className="text-ui-caption text-muted-foreground">{t('profile.tripRange',{from:number(current*TRIPS_PER_PAGE+1),to:number(current*TRIPS_PER_PAGE+shown.length),total:number(filtered.length)})}</span>
    {pages>1&&<nav aria-label={t('profile.tripPages')} className="flex items-center gap-1.5">
     <Button variant="outline" size="icon" aria-label={t('profile.tripPagePrevious')} disabled={!current} onClick={()=>setPage(current-1)}><ChevronLeft size={18}/></Button>
     {Array.from({length:Math.min(pages,5)},(_,i)=>firstNumber+i).map(value=><Button key={value} variant={value===current?'default':'outline'} size="icon" aria-current={value===current?'page':undefined} onClick={()=>setPage(value)}>{number(value+1)}</Button>)}
     <Button variant="outline" size="icon" aria-label={t('profile.tripPageNext')} disabled={current>=pages-1} onClick={()=>setPage(current+1)}><ChevronRight size={18}/></Button>
    </nav>}
   </div>
  </section>}
  {!all.length&&<ProfileTravelCollection list kind="trips" passport={{...passport,busy,error,retry:reload,data:busy||error?null:passport.data}} tripsOverride={all}/>}
  {error&&trips.length>0&&<div role="status" className="flex flex-wrap items-center gap-3 text-ui-label text-muted-foreground">{t('profile.travelUnavailable')}<Button variant="outline" onClick={()=>void more()}>{t('common.retry')}</Button></div>}
  {cursor&&!error&&<p role="status" className="m-0 text-ui-label text-muted-foreground">{t('common.loading')}</p>}
  <TripInvitations request={request}/>
 </section>
}
