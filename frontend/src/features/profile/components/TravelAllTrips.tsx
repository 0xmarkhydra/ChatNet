import { Link } from 'react-router-dom'
import { placeUrl } from '@/shared/api/places'
import { useState } from 'react'
import { ArrowLeft, CalendarDays, MapPin, Pencil, Plane, Plus } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { formatUiDate, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import type { TravelTrip } from '../api/travelPassport'
import { useTravelTripPages } from '../hooks/useTravelTripPages'
import type { ProfileRequest } from '../api/profile'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import JourneyTripTicket from './JourneyTripTicket'
import ProfileTravelCollection from './ProfileTravelCollection'
import ProfileTravelManager from './ProfileTravelManager'
import TravelCover from './TravelCover'
import { TravelPhotoOpener, type TravelMedia } from './TravelMediaViewer'
import { TripStages } from './TravelResources'
import { TripRecaps, TripMembers, TripInvitations } from './TravelJournalExtras'
import type { MediaAttachment } from '@/shared/utils/media'

type Filter='all'|'current'|'finished'|'planned'
export default function TravelAllTrips({request,username,sessionKey,passport,upload,photosFor}:{photosFor?:(destination:string,start:string,end:string)=>TravelMedia[];request:ProfileRequest;username:string;sessionKey:string;passport:TravelPassportState;upload?:(files:File[])=>Promise<MediaAttachment[]>}){
 const t=useUiTranslation(),locale=useUiLocale()
 const coverFor=(destination:string,start:string,end:string)=>photosFor?.(destination,start,end)[0]?.url
 const [filter,setFilter]=useState<Filter>('all')
 const [selection,setSelection]=useState<{id:string;day?:string}|null>(null)
 const [editor,setEditor]=useState<'create'|'edit'|null>(null)
 const {trips,cursor,busy,error,retry:reload,more}=useTravelTripPages(request,username,sessionKey)
 const today=new Date().toISOString().slice(0,10)
 const status=(trip:TravelTrip):Exclude<Filter,'all'>=>trip.current?'current':trip.endDate<today?'finished':'planned'
 const filtered=trips.filter(trip=>filter==='all'||status(trip)===filter)
 const selected=trips.find(trip=>trip.id===selection?.id)
 const filters=[['all','profile.travelFilterAll'],['current','profile.travelOngoingTrip'],['finished','profile.travelFinished'],['planned','profile.travelPlanned']] as const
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
  <div className="grid min-w-0 items-start gap-4 @min-[740px]:grid-cols-[minmax(0,1.65fr)_minmax(0,1fr)]">
    <div className="min-w-0 rounded-ui-xl border border-border-subtle bg-card p-4 sm:p-5">
      <TripStages key={selected.id+':'+(selection?.day??'')} initialDay={selection?.day??selected.startDate} request={request} trip={selected} username={username} upload={upload}/>
    </div>
    <aside className="grid min-w-0 gap-4 rounded-ui-xl border border-border-subtle bg-card p-4 sm:p-5">
    {!!selected.stops?.length && <section className="grid gap-2">
    <strong>{t('discover.privateStops')}</strong>
    {selected.stops.map(stop => <Link key={stop.id} to={placeUrl(stop.id)} className="flex min-h-control-touch items-center gap-2 rounded-ui-md bg-secondary px-3 text-primary no-underline"><MapPin size={16}/>{stop.name}</Link>)}
   </section>}
      <div className="grid gap-2">
        <span className="flex items-center gap-2 text-ui-label font-medium text-primary"><Plane size={18}/>{t(filters.find(([id])=>id===status(selected))![1])}</span>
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
 return <section className="grid min-w-0 gap-3">
  <header className="flex flex-wrap items-center justify-between gap-3">
    <h2 className="m-0 text-ui-display! font-bold">{t('profile.travelTrips')}</h2>
   <Button size="lg" disabled={!canWrite} onClick={()=>setEditor('create')}><Plus/>{t('profile.previewCreateTrip')}</Button>
  </header>
   <div className="flex flex-wrap gap-2">{filters.map(([id,label])=><Button key={id} size="sm" variant={filter===id?'secondary':'ghost'} aria-pressed={filter===id} className={filter===id?'rounded-full bg-accent text-primary cursor-pointer':'rounded-full text-muted-foreground hover:text-foreground cursor-pointer'} onClick={()=>setFilter(id)}>{t(label)}</Button>)}</div>
  {filtered.length ? <div className="@container grid min-w-0 gap-4.5">{filtered.map((trip,index)=><JourneyTripTicket key={trip.id} trip={trip} index={index} request={request} username={username} cover={coverFor?.(trip.destination,trip.startDate,trip.endDate)} open={day=>setSelection({id:trip.id,day})}/>)}</div>
    : <ProfileTravelCollection list kind="trips" passport={{...passport,busy:busy&&!trips.length,error:error&&!trips.length,retry:reload,data:busy&&!trips.length||error&&!trips.length?null:passport.data}} tripsOverride={filtered}/>}
  {error&&trips.length>0&&<div role="status" className="flex flex-wrap items-center gap-3 text-ui-label text-muted-foreground">{t('profile.travelUnavailable')}<Button variant="outline" onClick={()=>void more()}>{t('common.retry')}</Button></div>}
  {cursor&&<Button variant="outline" disabled={busy} onClick={()=>void more()}>{t('profile.loadMoreTrips')}</Button>}
  <TripInvitations request={request}/>
 </section>
}
