import { useState } from 'react'
import { CalendarDays, MapPin, Plane } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogTitle, DialogDescription } from '@/shared/ui/dialog'
import { formatUiDate, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import type { TravelTrip } from '../api/travelPassport'
import { useTravelTripPages } from '../hooks/useTravelTripPages'
import type { ProfileRequest } from '../api/profile'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import ProfileTravelCollection from './ProfileTravelCollection'
import ProfileTravelManager from './ProfileTravelManager'
import TravelCover from './TravelCover'
import { TripStages } from './TravelResources'
import { TripRecaps, TripMembers, TripInvitations } from './TravelJournalExtras'
import type { MediaAttachment } from '@/shared/utils/media'

type Filter='all'|'current'|'finished'|'planned'
export default function TravelAllTrips({request,username,sessionKey,passport,upload}:{request:ProfileRequest;username:string;sessionKey:string;passport:TravelPassportState;upload?:(files:File[])=>Promise<MediaAttachment[]>}){
 const t=useUiTranslation(),locale=useUiLocale()
 const [filter,setFilter]=useState<Filter>('all')
 const [selectedId,setSelectedId]=useState<string|null>(null)
 const {trips,cursor,busy,error,retry:reload,more}=useTravelTripPages(request,username,sessionKey)
 const today=new Date().toISOString().slice(0,10)
 const status=(trip:TravelTrip):Exclude<Filter,'all'>=>trip.current?'current':trip.endDate<today?'finished':'planned'
 const filtered=trips.filter(trip=>filter==='all'||status(trip)===filter)
 const selected=trips.find(trip=>trip.id===selectedId)
 const filters=[['all','profile.travelFilterAll'],['current','profile.travelOngoingTrip'],['finished','profile.travelFinished'],['planned','profile.travelPlanned']] as const
 const date=(day:string)=>formatUiDate(day,locale,{dateStyle:'medium',timeZone:'UTC'})
 return <section className="grid min-w-0 gap-3">
  <div className="flex flex-wrap items-center justify-between gap-2 rounded-ui-lg border border-solid border-border-subtle bg-card p-3">
   <div className="flex flex-wrap gap-2">{filters.map(([id,label])=><Button key={id} size="sm" variant={filter===id?'secondary':'ghost'} aria-pressed={filter===id} className={filter===id?'bg-accent text-primary cursor-pointer':'text-muted-foreground hover:text-foreground cursor-pointer'} onClick={()=>setFilter(id)}>{t(label)}</Button>)}</div>
   <ProfileTravelManager sessionKey={sessionKey} request={request} username={username} passport={{...passport,retry:()=>{passport.retry();reload()}}}/>
  </div>
  <ProfileTravelCollection list kind="trips" passport={{...passport,busy:busy&&!trips.length,error:error&&!trips.length,retry:reload,data:busy&&!trips.length||error&&!trips.length?null:passport.data}} tripsOverride={filtered} onTrip={trip=>setSelectedId(trip.id)}/>
  {error&&trips.length>0&&<div role="status" className="flex flex-wrap items-center gap-3 text-ui-label text-muted-foreground">{t('profile.travelUnavailable')}<Button variant="outline" onClick={()=>void more()}>{t('common.retry')}</Button></div>}
  {cursor&&<Button variant="outline" disabled={busy} onClick={()=>void more()}>{t('profile.loadMoreTrips')}</Button>}
  <TripInvitations request={request}/>
  <Dialog open={Boolean(selected)} onOpenChange={open=>{if(!open)setSelectedId(null)}}>
   {selected&&<DialogContent className="max-h-[90dvh] overflow-y-auto"><DialogTitle>{selected.title}</DialogTitle><DialogDescription>{selected.destination}</DialogDescription><TravelCover destination={selected.destination} className="block aspect-[2/1] w-full rounded-ui-lg"/><div className="grid gap-3"><span className="flex items-center gap-2 text-ui-body"><MapPin size={18}/>{selected.destination}</span><span className="flex items-center gap-2 text-ui-body"><CalendarDays size={18}/>{date(selected.startDate)} – {date(selected.endDate)}</span><span className="flex items-center gap-2 text-ui-body"><Plane size={18}/>{t(filters.find(([id])=>id===status(selected))![1])}</span>{selected.lookingForCompanion&&<p className="m-0 text-ui-label text-primary">{t('profile.travelCompanion')}</p>}<p className="m-0 text-ui-caption text-muted-foreground">{t(selected.shared?'profile.tripShared':'profile.passportPrivate')}</p></div><TripStages key={selected.id} request={request} trip={selected} username={username} upload={upload}/><TripRecaps key={'recap:'+selected.id} request={request} trip={selected} username={username}/><TripMembers key={'members:'+selected.id} request={request} trip={selected}/></DialogContent>}
  </Dialog>
 </section>
}