import { useEffect, useState, useRef } from 'react'
import { CalendarDays, MapPin, Plane } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogTitle, DialogDescription } from '@/shared/ui/dialog'
import { formatUiDate, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { readTravelTrips, TravelRequestError, type TravelTrip } from '../api/travelPassport'
import type { ProfileRequest } from '../api/profile'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import ProfileTravelCollection from './ProfileTravelCollection'
import ProfileTravelManager from './ProfileTravelManager'
import TravelCover from './TravelCover'
import TravelOfflineNotice from './TravelOfflineNotice'
import { subscribeTravelRefresh } from '../utils/travelRefresh'

type Filter='all'|'current'|'finished'|'planned'
export default function TravelAllTrips({request,username,sessionKey,passport}:{request:ProfileRequest;username:string;sessionKey:string;passport:TravelPassportState}){
 const t=useUiTranslation(),locale=useUiLocale()
 const [filter,setFilter]=useState<Filter>('all')
 const [trips,setTrips]=useState<TravelTrip[]>([])
 const [cursor,setCursor]=useState<string|null>(null)
 const [busy,setBusy]=useState(true)
 const [error,setError]=useState(false)
 const [stale,setStale]=useState(false)
 const [selectedId,setSelectedId]=useState<string|null>(null)
 const [revision,setRevision]=useState(0)
 const controller=useRef<AbortController|null>(null)
 const transport=useRef(request)
 useEffect(()=>{transport.current=request},[request])
 useEffect(()=>{
  const abort=new AbortController()
  controller.current=abort
  void readTravelTrips(transport.current,username,abort.signal).then(result=>{
   if(abort.signal.aborted)return
   setTrips(result.trips);setCursor(result.nextCursor);setError(false);setStale(false)
  }).catch(err=>{if(!abort.signal.aborted){setError(true);if(navigator.onLine===false&&err instanceof TypeError){setStale(true)}else{setTrips([]);setCursor(null);setStale(false);setSelectedId(null)}}}).finally(()=>{if(!abort.signal.aborted){setBusy(false);controller.current=null}})
  return()=>{abort.abort();controller.current?.abort()}
 },[username,revision])
 useEffect(()=>subscribeTravelRefresh(username,()=>{setBusy(true);setRevision(v=>v+1)}),[username])
 const reload=()=>{setBusy(true);setError(false);setRevision(v=>v+1)}
 const more=async()=>{
  if(!cursor||controller.current)return
  const abort=new AbortController();controller.current=abort;setBusy(true);setError(false)
  try {const result=await readTravelTrips(transport.current,username,abort.signal,cursor);if(!abort.signal.aborted){setTrips(old=>[...new Map([...old,...result.trips].map(trip=>[trip.id,trip])).values()]);setCursor(result.nextCursor)}}catch(err){if(!abort.signal.aborted){setError(true);if(err instanceof TravelRequestError&&err.status<500){setTrips([]);setCursor(null);setSelectedId(null);setStale(false)}else if(navigator.onLine===false&&err instanceof TypeError)setStale(true)}}finally{if(!abort.signal.aborted){setBusy(false);controller.current=null}}
 }
 const today=new Date().toISOString().slice(0,10)
 const status=(trip:TravelTrip):Exclude<Filter,'all'>=>trip.current?'current':trip.endDate<today?'finished':'planned'
 const filtered=(passport.data?.isOwner?trips:[]).filter(trip=>filter==='all'||status(trip)===filter)
 const selected=(passport.data?.isOwner?trips:[]).find(trip=>trip.id===selectedId)
 const filters=[['all','profile.travelFilterAll'],['current','profile.travelOngoingTrip'],['finished','profile.travelFinished'],['planned','profile.travelPlanned']] as const
 const date=(day:string)=>formatUiDate(day,locale,{dateStyle:'medium',timeZone:'UTC'})
 return <section className="grid min-w-0 gap-3">
  <div className="flex flex-wrap items-center justify-between gap-2 rounded-ui-lg border border-solid border-border-subtle bg-card p-3">
   <div className="flex flex-wrap gap-2">{filters.map(([id,label])=><Button key={id} size="sm" variant={filter===id?'secondary':'ghost'} aria-pressed={filter===id} className={filter===id?'bg-accent text-primary cursor-pointer':'text-muted-foreground hover:text-foreground cursor-pointer'} onClick={()=>setFilter(id)}>{t(label)}</Button>)}</div>
   <ProfileTravelManager sessionKey={sessionKey} request={request} username={username} passport={{...passport,retry:()=>{passport.retry();reload()}}}/>
  </div>
  {(stale&&trips.length>0&&passport.data?.isOwner||passport.stale)&&<TravelOfflineNotice retry={()=>{passport.retry();reload()}}/>}
  <ProfileTravelCollection list kind="trips" passport={{...passport,busy:busy&&!trips.length,error:error&&!trips.length,retry:reload,data:busy&&!trips.length||error&&!trips.length?null:passport.data}} tripsOverride={filtered} onTrip={trip=>setSelectedId(trip.id)}/>
  {error&&!stale&&trips.length>0&&passport.data?.isOwner&&<div role="status" className="flex flex-wrap items-center gap-3 text-ui-label text-muted-foreground">{t('profile.travelUnavailable')}<Button variant="outline" onClick={reload}>{t('common.retry')}</Button></div>}
  {cursor&&!stale&&passport.data?.isOwner&&<Button variant="outline" disabled={busy} onClick={()=>void more()}>{t('profile.loadMoreTrips')}</Button>}
  <Dialog open={Boolean(selected)} onOpenChange={open=>{if(!open)setSelectedId(null)}}>
   {selected&&<DialogContent className="max-h-[90dvh] overflow-y-auto"><DialogTitle>{selected.title}</DialogTitle><DialogDescription>{selected.destination}</DialogDescription><TravelCover destination={selected.destination} className="block aspect-[2/1] w-full rounded-ui-lg"/><div className="grid gap-3"><span className="flex items-center gap-2 text-ui-body"><MapPin size={18}/>{selected.destination}</span><span className="flex items-center gap-2 text-ui-body"><CalendarDays size={18}/>{date(selected.startDate)} – {date(selected.endDate)}</span><span className="flex items-center gap-2 text-ui-body"><Plane size={18}/>{t(filters.find(([id])=>id===status(selected))![1])}</span>{selected.lookingForCompanion&&<p className="m-0 text-ui-label text-primary">{t('profile.travelCompanion')}</p>}<p className="m-0 text-ui-caption text-muted-foreground">{t(selected.shared?'profile.tripShared':'profile.passportPrivate')}</p></div></DialogContent>}
  </Dialog>
 </section>
}