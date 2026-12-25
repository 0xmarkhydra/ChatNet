import {useState} from 'react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import type { ApiRequest } from '@/shared/types/api'
import type { Place } from '@/shared/api/places'
import { hubCreate, type HubInput, type HubKind, type HubTopic, type HubTrip } from '../api/travelCommunity'
import { useHubAction } from '../hooks/useHubRead'
import { HubError, HubField, hubField, hubPanel } from './HubControls'

export type HubOptions={places:Place[];topics:HubTopic[];trips:HubTrip[]}
export default function HubEntryEditor({request,kind,options,place,topic,onCreated,onClose}:{request:ApiRequest;kind:HubKind;options:HubOptions;place:string;topic:string;onCreated:()=>void;onClose:()=>void}) {
  const t=useUiTranslation()
  const [value,setValue]=useState<HubInput>({kind,title:'',body:'',placeId:place,topicKey:topic,startDate:'',endDate:'',capacity:kind==='question'?0:4,published:false})
  const [draft,setDraft]=useState<{key:string;body:HubInput}|null>(null)
  const action=useHubAction()
  const locked=action.busy||draft!==null
  function set<K extends keyof HubInput>(key:K,v:HubInput[K]){setValue(old=>({...old,[key]:v}))}
  function selectTrip(id:string){
    const trip=options.trips.find(x=>x.id===id)
    setValue(old=>({...old,tripId:trip?.id,startDate:trip?.startDate??'',endDate:trip?.endDate??''}))
  }
  function submit(){
    const body={...value,title:value.title.trim(),body:value.body.trim()}
    const next=draft??{key:crypto.randomUUID(),body}
    setDraft(next)
    void action.run(()=>hubCreate(request,next.key,next.body),onCreated)
  }
  const dateError=kind!=='question'&&(!value.startDate||!value.endDate||value.endDate<value.startDate)
  return <form className={hubPanel} onSubmit={event=>{event.preventDefault();submit()}}>
    <h3 className="text-base font-semibold">{t('discover.hubCreate')}</h3>
    <HubField label={t('discover.hubTitle')}><input className={hubField} value={value.title} maxLength={120} required disabled={locked} onChange={e=>set('title',e.target.value)}/></HubField>
    <HubField label={t('discover.hubBody')}><textarea className={hubField} value={value.body} maxLength={2000} rows={3} required disabled={locked} onChange={e=>set('body',e.target.value)}/></HubField>
    <div className="grid gap-2 sm:grid-cols-2">
      <HubField label={t('discover.places')}><select className={hubField} required value={value.placeId} disabled={locked} onChange={e=>set('placeId',e.target.value)}><option value="">{t('discover.hubChoose')}</option>{options.places.map(p=><option key={p.id} value={p.id}>{p.name}</option>)}</select></HubField>
      <HubField label={t('feed.topicDestination')}><select className={hubField} required value={value.topicKey} disabled={locked} onChange={e=>set('topicKey',e.target.value)}><option value="">{t('discover.hubChoose')}</option>{options.topics.map(p=><option key={p.key} value={p.key}>{p.name}</option>)}</select></HubField>
    </div>
    {kind==='companion'&&<HubField label={t('discover.hubTrip')}><select className={hubField} value={value.tripId??''} disabled={locked} onChange={e=>selectTrip(e.target.value)}><option value="">{t('discover.hubNoTrip')}</option>{options.trips.map(p=><option key={p.id} value={p.id}>{p.title}</option>)}</select></HubField>}
    {kind!=='question'&&<div className="grid gap-2 sm:grid-cols-3">
      <HubField label={t('discover.hubFrom')}><input className={hubField} type="date" required value={value.startDate} disabled={locked||!!value.tripId} onChange={e=>set('startDate',e.target.value)}/></HubField>
      <HubField label={t('discover.hubTo')}><input className={hubField} type="date" required min={value.startDate} value={value.endDate} disabled={locked||!!value.tripId} onChange={e=>set('endDate',e.target.value)}/></HubField>
      <HubField label={t('discover.hubCapacity')}><input className={hubField} type="number" min={1} max={30} required value={value.capacity} disabled={locked} onChange={e=>set('capacity',Number(e.target.value))}/></HubField>
    </div>}
    <label className="flex items-start gap-2 text-sm"><input type="checkbox" checked={value.published} disabled={locked} onChange={e=>set('published',e.target.checked)}/>{t('discover.hubPublish')}</label>
    <p className="text-xs text-muted-foreground">{t('discover.hubPrivacy')}</p>
    <HubError failed={action.failed}/>
    {draft&&action.failed&&<p role="status" className="text-sm">{t('discover.hubRetryDraft')}</p>}
    <div className="flex flex-wrap gap-2">
      <Button type="submit" disabled={action.busy||(!draft&&(!value.title.trim()||!value.body.trim()||!value.placeId||!value.topicKey||dateError))}>{t(draft?'common.retry':'discover.hubCreate')}</Button>
      <Button variant="outline" type="button" disabled={action.busy} onClick={()=>{if(!draft||window.confirm(t('discover.hubAbandon')))onClose()}}>{t('common.cancel')}</Button>
      {draft&&action.failed&&<Button type="button" variant="outline" onClick={()=>{if(window.confirm(t('discover.hubAbandon')))setDraft(null)}}>{t('discover.hubEditDraft')}</Button>}
    </div>
  </form>
}
