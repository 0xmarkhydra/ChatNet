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
import { TravelPhotoOpener, type TravelMedia } from './TravelMediaViewer'
import { TripStages } from './TravelResources'
import { TripRecaps, TripMembers, TripInvitations } from './TravelJournalExtras'
import type { MediaAttachment } from '@/shared/utils/media'

type Filter='all'|'current'|'finished'|'planned'
export default function TravelAllTrips({request,username,sessionKey,passport,upload,photosFor}:{photosFor?:(destination:string,start:string,end:string)=>TravelMedia[];request:ProfileRequest;username:string;sessionKey:string;passport:TravelPassportState;upload?:(files:File[])=>Promise<MediaAttachment[]>}){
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
  <header className="flex flex-wrap items-center justify-between gap-3">
    <h2 className="m-0 text-ui-display! font-bold">{t('profile.travelTrips')}</h2>
   <ProfileTravelManager createOnOpen sessionKey={sessionKey} request={request} username={username} passport={{...passport,retry:()=>{passport.retry();reload()}}}/>
  </header>
   <div className="flex flex-wrap gap-2">{filters.map(([id,label])=><Button key={id} size="sm" variant={filter===id?'secondary':'ghost'} aria-pressed={filter===id} className={filter===id?'rounded-full bg-accent text-primary cursor-pointer':'rounded-full text-muted-foreground hover:text-foreground cursor-pointer'} onClick={()=>setFilter(id)}>{t(label)}</Button>)}</div>
  <ProfileTravelCollection photosFor={photosFor} list kind="trips" passport={{...passport,busy:busy&&!trips.length,error:error&&!trips.length,retry:reload,data:busy&&!trips.length||error&&!trips.length?null:passport.data}} tripsOverride={filtered} onTrip={trip=>setSelectedId(trip.id)}/>
  {error&&trips.length>0&&<div role="status" className="flex flex-wrap items-center gap-3 text-ui-label text-muted-foreground">{t('profile.travelUnavailable')}<Button variant="outline" onClick={()=>void more()}>{t('common.retry')}</Button></div>}
  {cursor&&<Button variant="outline" disabled={busy} onClick={()=>void more()}>{t('profile.loadMoreTrips')}</Button>}
  <TripInvitations request={request}/>
  <Dialog open={Boolean(selected)} onOpenChange={open=>{if(!open)setSelectedId(null)}}>
   {selected && <DialogContent className="max-h-[90dvh] w-[calc(100%-1.5rem)] max-w-5xl gap-4 overflow-y-auto p-4 sm:p-6">
    <DialogTitle className="sr-only">{selected.title}</DialogTitle>
    <DialogDescription className="sr-only">{selected.destination}</DialogDescription>
    <header className="grid overflow-hidden rounded-ui-xl border border-border-subtle bg-card sm:grid-cols-[minmax(0,1fr)_minmax(0,1.5fr)]">
      <div className="relative">
        <TravelCover src={photosFor?.(selected.destination,selected.startDate,selected.endDate)[0]?.url} destination={selected.destination} className="aspect-[2/1] size-full min-h-32 sm:aspect-auto" />
        <TravelPhotoOpener modal items={photosFor?.(selected.destination,selected.startDate,selected.endDate) ?? []} className="absolute inset-0 size-full" icon={false} />
      </div>
      <div className="grid min-w-0 content-center gap-3 p-4 sm:p-6">
        <span className="flex items-center gap-2 text-ui-label font-medium text-primary"><Plane size={18}/>{t(filters.find(([id])=>id===status(selected))![1])}</span>
        <h2 className="m-0 wrap-anywhere text-ui-display font-bold">{selected.title}</h2>
        <span className="flex items-start gap-2 text-ui-body"><MapPin size={18} className="shrink-0"/>{selected.destination}</span>
        <div className="grid gap-2 border-t border-dashed border-border-subtle pt-3">
          <span className="flex items-center gap-2 text-ui-label"><CalendarDays size={18} className="shrink-0"/>{date(selected.startDate)} – {date(selected.endDate)}</span>
          <span className="text-ui-caption text-muted-foreground">{t(selected.shared?'profile.tripShared':'profile.passportPrivate')}</span>
          {selected.lookingForCompanion && <span className="text-ui-label text-primary">{t('profile.travelCompanion')}</span>}
        </div>
      </div>
    </header>
    <div className="grid min-w-0 items-start gap-4 lg:grid-cols-[minmax(0,1.65fr)_minmax(0,1fr)]">
      <div className="min-w-0 rounded-ui-lg border border-border-subtle bg-card p-3 sm:p-4">
        <TripStages key={selected.id} request={request} trip={selected} username={username} upload={upload}/>
      </div>
      <aside className="grid min-w-0 gap-4 rounded-ui-lg border border-border-subtle bg-card p-3 sm:p-4">
        <TripMembers key={'members:'+selected.id} request={request} trip={selected}/>
        <TripRecaps key={'recap:'+selected.id} request={request} trip={selected} username={username}/>
      </aside>
    </div>
   </DialogContent>}
  </Dialog>
 </section>
}