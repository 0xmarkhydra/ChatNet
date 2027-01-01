import { Fragment, useEffect, useMemo, useState } from 'react'
import { ArrowLeft, CalendarDays, ChevronLeft, ChevronRight, Images, MapPin } from 'lucide-react'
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
import TripDetail from './TripDetail'
import { TripInvitations } from './TripInvitations'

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
export default function TravelAllTrips({request,username,sessionKey,passport,photosFor,initialSelection}:{initialSelection?:{id:string;day?:string};photosFor?:(destination:string,start:string,end:string)=>TravelMedia[];request:ProfileRequest;username:string;sessionKey:string;passport:TravelPassportState;}){
 const t=useUiTranslation(),locale=useUiLocale()
 const coverFor=(destination:string,start:string,end:string)=>photosFor?.(destination,start,end)[0]?.url
 const [today]=useState(()=>new Date().toLocaleDateString('sv'))
 const [sort,setSort]=useState<TripSort>('new'),[year,setYear]=useState(''),[page,setPage]=useState(0)
 const [selection,setSelection]=useState<{id:string;day?:string}|null>(initialSelection??null)
 const [editor,setEditor]=useState<'edit'|null>(null)
 const {trips,cursor,busy,error,retry:reload,more}=useTravelTripPages(request,username,sessionKey)
 // Sorting and paging need the whole list.
 useEffect(()=>{if(cursor&&!busy&&!error)void more()},[cursor,busy,error,more])
 const currentTrip=passport.data?.currentTrip
 const all=useMemo(()=>currentTrip&&!trips.some(trip=>trip.id===currentTrip.id)
   ?[{...currentTrip,current:true},...trips]:trips,[currentTrip,trips])
 const {featured,upcoming,past,years}=useMemo(()=>{
  const featured=featuredTrip(all,today)
  const isPast=(trip:TravelTrip)=>trip.endDate.slice(0,10)<today
  const upcoming=all.filter(trip=>!isPast(trip)&&trip.id!==featured?.id).sort((a,b)=>a.startDate.localeCompare(b.startDate))
  const past=all.filter(isPast)
  const years=[...new Set(past.map(trip=>trip.startDate.slice(0,4)))].sort().reverse()
  return {featured,upcoming,past,years}
 },[all,today])
 const activeYear=years.includes(year)?year:''
 const filtered=useMemo(()=>sortTrips(past,sort,activeYear),[past,sort,activeYear])
 const pages=Math.max(1,Math.ceil(filtered.length/TRIPS_PER_PAGE)),current=Math.min(page,pages-1)
 const shown=filtered.slice(current*TRIPS_PER_PAGE,(current+1)*TRIPS_PER_PAGE)
 const firstNumber=Math.max(0,Math.min(current-2,pages-5))
 const number=(value:number)=>formatUiNumber(value,locale)
 const coverOf=(trip:TravelTrip)=>trip.cover?.url??coverFor(trip.destination,trip.startDate,trip.endDate)
 const row=(trip:TravelTrip)=><TripRow key={trip.id} trip={trip} request={request} cover={coverOf(trip)} photos={photosFor?.(trip.destination,trip.startDate,trip.endDate).length??0} open={()=>setSelection({id:trip.id})}/>
 const sorts=[['new','profile.tripSortNew'],['old','profile.tripSortOld'],['long','profile.tripSortLong']] as const
 const select='min-h-control-touch min-w-0 rounded-ui-md border border-solid border-border-subtle bg-card px-3 text-ui-label! text-foreground'
 const selected=all.find(trip=>trip.id===selection?.id)
 const canWrite=!!passport.data?.isOwner && !passport.busy && !passport.error
 const refresh=()=>{passport.retry();reload()}
 if (editor && selected) return <section className="grid min-w-0 gap-4">
  <header className="flex min-w-0 items-center gap-3"><Button variant="ghost" size="icon" aria-label={t('profile.travelTrips')} onClick={()=>setEditor(null)}><ArrowLeft size={22}/></Button><h2 className="m-0 text-ui-display! font-bold">{t('common.edit')}</h2></header>
  <ProfileTravelManager inline coverFor={coverFor} editTrip={selected} coverSrc={coverFor?.(selected.destination,selected.startDate,selected.endDate)} sessionKey={sessionKey} request={request} username={username} passport={{...passport,retry:refresh}} onFormClose={()=>setEditor(null)}/>
 </section>
 if (selected) return <TripDetail key={selected.id} request={request} trip={selected} username={username} today={today} initialDay={selection?.day} photos={photosFor?.(selected.destination,selected.startDate,selected.endDate)??[]} cover={coverOf(selected)} canWrite={canWrite} onBack={()=>{setSelection(null);reload()}} onEdit={()=>setEditor('edit')}/>
 return <section className="@container grid min-w-0 gap-4">
  <header className="flex flex-wrap items-center justify-between gap-3">
   <h2 className="m-0 text-ui-display! font-bold">{t('profile.travelTrips')}</h2>
   <div className="flex flex-wrap items-center gap-2"><TripInvitations request={request}/><ProfileTravelManager createOnOpen onCreated={id=>setSelection({id})} sessionKey={sessionKey} request={request} username={username} passport={{...passport,retry:refresh}}/></div>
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
 </section>
}
