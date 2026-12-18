import { useState } from 'react'
import { Link } from 'react-router-dom'
import { Button } from '@/shared/ui/button'
import { useUiTranslation } from '@/shared/i18n/locale'
import { feedPostPath } from '@/shared/utils/feedPostPath'
import type { ProfileRequest } from '../api/profile'
import type { TravelTrip } from '../api/travelPassport'
import { invitationPath, publishRecap, readRecaps, readMembers, readInvitations, readSharedStages, sharedStagePath, tripRoot, writeTravelResource, type TripInvitation, type TripStage } from '../api/travelResources'
import { useTravelResources, useTravelMutation } from '../hooks/useTravelResources'
import { useTravelDraft } from '../hooks/useTravelDraft'
import { Choices, ReferenceLinks, PageState } from './TravelResources'
import { TripFriendPicker } from './TripPlannerFields'
import { TravelPhotoGrid } from './TravelMediaViewer'

const input='min-h-control-touch w-full min-w-0 rounded-ui-md border border-border bg-card px-3 py-2 text-foreground'
const field='grid min-w-0 gap-1 text-ui-label font-medium'
type Geo = {latitude:number;longitude:number;accuracy:number;capturedAt:string}
type Recap = {id:string;content:string;visibility:'private'|'public'|'friends';placeId:string|null;location?:Geo;submitted?:boolean}
function position():Promise<Geo>{
  return new Promise((resolve,reject)=>{
    if (!navigator.geolocation) { reject(Error('location unavailable')); return }
    navigator.geolocation.getCurrentPosition(p=>resolve({latitude:p.coords.latitude,longitude:p.coords.longitude,accuracy:p.coords.accuracy,capturedAt:new Date(p.timestamp).toISOString()}),reject,{enableHighAccuracy:true,maximumAge:0,timeout:15000})
  })
}
export function TripRecaps({request,trip,username}:{request:ProfileRequest;trip:TravelTrip;username:string}){
 const t=useUiTranslation()
 const data=useTravelResources(async signal=>({items:(await readRecaps(request,trip.id,signal)).map(id=>({id:String(id)})),nextCursor:null}))
 const mutation=useTravelMutation(data.reload)
 const [draft,setDraft,storageError]=useTravelDraft<Recap>('recap:'+username+':'+trip.id)
 function submit(){
  if(!draft)return
  void mutation.run(async signal=>{
    const location=draft.visibility==='public'?(draft.location??await position()):undefined
    if(signal.aborted)return
    const next={...draft,location,submitted:true};setDraft(next)
    await publishRecap(request,{travelTripId:trip.id,content:next.content,visibility:next.visibility,background:'',attachments:[],placeId:next.visibility==='public'?next.placeId??'':undefined,publishLocation:location},next.id,signal)
  },()=>setDraft(null))
 }
 return <section className="grid gap-3 border-t border-border pt-3">
  <h3 className="text-ui-section font-bold">{t('profile.travelRecap')}</h3>
  {!draft&&<Button onClick={()=>setDraft({id:crypto.randomUUID(),content:trip.title+'\n'+trip.destination,visibility:'private',placeId:null})}>{t('profile.travelPublishRecap')}</Button>}
  {draft&&<form className="grid gap-2" onSubmit={e=>{e.preventDefault();submit()}}>
    <p className="text-ui-caption text-muted-foreground">{t('profile.travelRecapHint')}</p>
    <textarea aria-label={t('profile.travelRecap')} className={input+' min-h-32'} required maxLength={5000} disabled={mutation.busy||draft.submitted} value={draft.content} onChange={e=>setDraft({...draft,content:e.target.value})}/>
    <label className={field}>{t('profile.visibility')}<select className={input} disabled={mutation.busy||draft.submitted} value={draft.visibility} onChange={e=>setDraft({...draft,visibility:e.target.value as Recap['visibility'],location:undefined})}>
      <option value="private">{t('profile.passportPrivate')}</option><option value="friends">{t('contacts.friends')}</option><option value="public">{t('profile.travelSharedCollection')}</option>
    </select></label>
    {draft.visibility==='public'&&<><p className="text-ui-caption">{t('profile.travelRecapLocation')}</p><Choices request={request} value={{placeId:draft.placeId,postId:null}} disabled={mutation.busy||!!draft.submitted} onChange={v=>setDraft({...draft,placeId:v.placeId})} placesOnly/></>}
    {draft.submitted&&<p className="text-ui-caption">{t('profile.travelRecapRetry')}</p>}
    <div className="flex flex-wrap gap-2"><Button type="button" variant="outline" disabled={mutation.busy} onClick={()=>setDraft(null)}>{t('common.cancel')}</Button><Button type="submit" disabled={mutation.busy||!draft.content.trim()}>{t(draft.submitted?'common.retry':'profile.travelPublishRecap')}</Button></div>
  </form>}
  {(mutation.error||storageError)&&<p role="alert">{t('profile.tripWriteFailed')}</p>}
  {data.items.map(p=><Link key={p.id} to={feedPostPath(Number(p.id))} className="text-primary underline">{t('profile.travelOpenPost')} · {p.id}</Link>)}
  <PageState data={data}/>
 </section>
}
export function TripMembers({request,trip}:{request:ProfileRequest;trip:TravelTrip}){
 const t=useUiTranslation(),[selectedFriends,setSelectedFriends]=useState<string[]>([])
 const data=useTravelResources(async signal=>({items:(await readMembers(request,trip.id,signal)).map(v=>({...v,id:v.username})),nextCursor:null}))
 const mutation=useTravelMutation(data.reload)
 const path=tripRoot(trip.id)+'/members/'
 return <section className="grid gap-3 border-t border-border pt-3">
  <h3 className="text-ui-section font-bold">{t('profile.travelMembers')}</h3><p className="text-ui-caption text-muted-foreground">{t('profile.travelInviteHint')}</p>
  <form className="grid gap-2" onSubmit={e=>{e.preventDefault();void mutation.run(async signal=>{
    for(const name of selectedFriends){await writeTravelResource(request,path+encodeURIComponent(name),{},signal);if(!signal.aborted)setSelectedFriends(prev=>prev.filter(v=>v!==name))}
  })}}>
   <TripFriendPicker request={request} selected={selectedFriends} onChange={setSelectedFriends} disabled={mutation.busy} excluded={data.items.map(v=>v.username)}/>
   {selectedFriends.length>0&&<Button type="submit" disabled={mutation.busy}>{t('profile.travelInvite')} ({selectedFriends.length})</Button>}
  </form>
  {mutation.error&&<p role="alert">{t('profile.tripWriteFailed')}</p>}
  {data.items.map(v=><div key={v.id} className="flex flex-wrap items-center gap-2 rounded-ui-md border border-border p-3"><strong>{v.username}</strong><span className="flex-1 text-ui-caption">{t(v.accepted?'profile.travelAccepted':'profile.travelPending')}</span><Button variant="outline" disabled={mutation.busy} onClick={()=>void mutation.run(signal=>writeTravelResource(request,path+encodeURIComponent(v.username),null,signal))}>{t('profile.travelRevoke')}</Button></div>)}
  <PageState data={data}/>
 </section>
}
function SharedStages({request,invite}:{request:ProfileRequest;invite:TripInvitation}){
 const t=useUiTranslation()
 const data=useTravelResources((signal,after)=>readSharedStages(request,invite.owner,invite.id,signal,after))
 const mutation=useTravelMutation(data.reload)
 const [draft,setDraft]=useState<TripStage|null>(null)
 return <div className="grid gap-2">
  {data.items.map(item=><article key={item.id} className="grid gap-2 rounded-ui-md border border-border p-3">
    <time dateTime={item.day}>{item.day}</time><p className="whitespace-pre-wrap wrap-anywhere">{item.note}</p><ReferenceLinks item={item}/>
    <TravelPhotoGrid photos={item.photos ?? []} location={item.placeName} date={item.day} className="flex flex-wrap gap-2" imageClassName="size-24 rounded-ui-md" />
    <Button variant="outline" disabled={mutation.busy||!!draft} onClick={()=>setDraft(item)}>{t('common.edit')}</Button>
  </article>)}
  {draft&&<form className="grid gap-2" onSubmit={e=>{e.preventDefault();void mutation.run(signal=>writeTravelResource(request,sharedStagePath(invite.owner,invite.id)+'/'+draft.id,{day:draft.day,note:draft.note,placeId:draft.placeId,version:draft.version},signal),()=>setDraft(null))}}>
    <label className={field}>{t('profile.previewDay')}<input type="date" required className={input} value={draft.day} disabled={mutation.busy} onChange={e=>setDraft({...draft,day:e.target.value})}/></label>
    <label className={field}>{t('profile.travelNotes')}<textarea maxLength={2000} className={input} value={draft.note} disabled={mutation.busy} onChange={e=>setDraft({...draft,note:e.target.value})}/></label>
    <Choices request={request} value={draft} placesOnly disabled={mutation.busy} onChange={v=>setDraft({...draft,placeId:v.placeId})}/>
    <div className="flex flex-wrap gap-2"><Button type="button" variant="outline" disabled={mutation.busy} onClick={()=>{setDraft(null);data.reload()}}>{t('common.cancel')}</Button><Button type="submit" disabled={mutation.busy}>{t('common.save')}</Button></div>
  </form>}
  {mutation.error&&<p role="alert">{t('profile.travelVersionConflict')}</p>}
  <PageState data={data}/>
 </div>
}
export function TripInvitations({request}:{request:ProfileRequest}){
 const t=useUiTranslation(),[selected,setSelected]=useState('')
 const data=useTravelResources(async signal=>({items:(await readInvitations(request,signal)).map(v=>({...v,tripId:v.id,id:v.owner+':'+v.id})),nextCursor:null}))
 const mutation=useTravelMutation(data.reload)
 return <section className="grid gap-3 rounded-ui-lg border border-border bg-card p-4">
  <h2 className="text-ui-section font-bold">{t('profile.travelInvitations')}</h2>
  {mutation.error&&<p role="alert">{t('profile.tripWriteFailed')}</p>}
  {data.items.map(v=><article key={v.id} className="grid gap-2 rounded-ui-md border border-border p-3">
   <strong>{v.title}</strong><span className="text-ui-caption">{v.owner}</span>
   <div className="flex flex-wrap gap-2">{v.accepted?<Button onClick={()=>setSelected(selected===v.id?'':v.id)}>{t('profile.previewItinerary')}</Button>:<Button disabled={mutation.busy} onClick={()=>void mutation.run(signal=>writeTravelResource(request,invitationPath(v.owner,v.tripId),{},signal))}>{t('profile.travelAccept')}</Button>}
    <Button variant="outline" disabled={mutation.busy} onClick={()=>void mutation.run(signal=>writeTravelResource(request,invitationPath(v.owner,v.tripId),null,signal),()=>setSelected(''))}>{t('profile.travelDecline')}</Button></div>
   {v.accepted&&selected===v.id&&<SharedStages request={request} invite={{...v,id:v.tripId}}/>}
  </article>)}
  <PageState data={data}/>
 </section>
}