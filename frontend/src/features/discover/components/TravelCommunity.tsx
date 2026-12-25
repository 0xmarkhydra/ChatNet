import {useState} from 'react'
import {Button} from '@/shared/ui/button'
import {useUiTranslation, type UiCopyKey} from '@/shared/i18n/locale'
import type {ApiRequest} from '@/shared/types/api'
import {hubEntries,hubOptions,type HubFilter,type HubKind} from '../api/travelCommunity'
import {useHubPage,useHubRead} from '../hooks/useHubRead'
import HubEntryEditor from './HubEntryEditor'
import HubEntryCard from './HubEntryCard'
import {HubField,HubStatus,hubField,hubPanel} from './HubControls'
import {HubGroups,HubLocals} from './HubConnections'

type Tab=HubKind|'groups'|'locals'
const tabs:{id:Tab;label:UiCopyKey}[]=[
  {id:'groups',label:'discover.hubGroups'},{id:'question',label:'discover.hubQuestions'},
  {id:'event',label:'discover.hubEvents'},{id:'companion',label:'discover.hubCompanions'},
  {id:'locals',label:'discover.hubLocals'},
]
function Entries({request,filter}:{request:ApiRequest;filter:HubFilter}) {
  const page=useHubPage((before,signal)=>hubEntries(request,filter,before,signal),item=>item.id)
  return <section className="grid gap-3">{page.items.map(entry=><HubEntryCard key={entry.id} request={request} entry={entry} onChange={page.reload}/>)}<HubStatus {...page} count={page.items.length}/></section>
}
export default function TravelCommunity({request,initialPlace='',initialTopic='',search=''}:{request:ApiRequest;initialPlace?:string;initialTopic?:string;search?:string}) {
  const t=useUiTranslation()
  const [tab,setTab]=useState<Tab>('question'),[place,setPlace]=useState(initialPlace),[topic,setTopic]=useState(initialTopic)
  const [query,setQuery]=useState(search),[q,setQ]=useState(search),[from,setFrom]=useState(''),[to,setTo]=useState('')
  const [dates,setDates]=useState({from:'',to:''}),[mine,setMine]=useState(false),[creating,setCreating]=useState(false),[revision,setRevision]=useState(0)
  const options=useHubRead(signal=>hubOptions(request,signal))
  const entryTab=tab!=='groups'&&tab!=='locals'
  const filter:HubFilter={kind:entryTab?tab:'question',place,topic,q,from:tab==='question'?'':dates.from,to:tab==='question'?'':dates.to,mine}
  return <section className="grid min-w-0 gap-4">
    <header className={hubPanel}><h2 className="text-xl font-semibold">{t('discover.hubNav')}</h2><p className="text-sm text-muted-foreground">{t('discover.hubHint')}</p>
      <div className="flex flex-wrap gap-2" aria-label={t('discover.hubNav')}>{tabs.map(item=><Button key={item.id} size="sm" variant={tab===item.id?'default':'outline'} aria-pressed={tab===item.id} disabled={creating} onClick={()=>{setTab(item.id);setCreating(false)}}>{t(item.label)}</Button>)}</div>
    </header>
    <aside className="rounded-xl border border-border bg-secondary p-3 text-sm">{t('discover.hubSafety')}</aside>
    {!options.data?<HubStatus status={options.failed?'error':'loading'} count={0} retry={options.reload} more={()=>{}}/>:<>
      <form className={hubPanel} onSubmit={e=>{e.preventDefault();setQ(query.trim());setDates({from,to})}}>
        <div className="grid gap-2 sm:grid-cols-2">
          <HubField label={t('discover.places')}><select className={hubField} disabled={creating} value={place} onChange={e=>setPlace(e.target.value)}><option value="">{t('common.all')}</option>{options.data[0].map(p=><option key={p.id} value={p.id}>{p.name}</option>)}</select></HubField>
          {entryTab&&<HubField label={t('feed.topicDestination')}><select className={hubField} disabled={creating} value={topic} onChange={e=>setTopic(e.target.value)}><option value="">{t('common.all')}</option>{options.data[1].map(p=><option key={p.key} value={p.key}>{p.name}</option>)}</select></HubField>}
          {tab!=='locals'&&<HubField label={t('discover.hubSearch')}><input className={hubField} maxLength={100} value={query} disabled={creating} onChange={e=>setQuery(e.target.value)}/></HubField>}
          {(tab==='event'||tab==='companion')&&<><HubField label={t('discover.hubFrom')}><input className={hubField} type="date" value={from} disabled={creating} onChange={e=>setFrom(e.target.value)}/></HubField><HubField label={t('discover.hubTo')}><input className={hubField} type="date" min={from} value={to} disabled={creating} onChange={e=>setTo(e.target.value)}/></HubField></>}
        </div>
        <div className="flex flex-wrap items-center gap-2">
          {tab!=='locals'&&<Button type="submit" size="sm" variant="outline" disabled={creating||!!(from&&to&&from>to)}>{t('discover.hubApply')}</Button>}
          {entryTab&&<><Button type="button" size="sm" variant={mine?'default':'outline'} aria-pressed={mine} disabled={creating} onClick={()=>setMine(v=>!v)}>{t('discover.hubMine')}</Button><Button type="button" size="sm" disabled={creating} onClick={()=>setCreating(true)}>{t('discover.hubCreate')}</Button></>}
        </div>
      </form>
      {entryTab&&creating&&<HubEntryEditor request={request} kind={tab} place={place} topic={topic} options={{places:options.data[0],topics:options.data[1],trips:options.data[2]}} onClose={()=>setCreating(false)} onCreated={()=>{setCreating(false);setMine(true);setPlace('');setTopic('');setQ('');setQuery('');setDates({from:'',to:''});setFrom('');setTo('');setRevision(v=>v+1)}}/>}
      {entryTab?<Entries key={JSON.stringify([filter,revision])} request={request} filter={filter}/>:tab==='groups'?<HubGroups key={JSON.stringify([place,q])} request={request} place={place} q={q} options={{places:options.data[0],topics:options.data[1],trips:options.data[2]}}/>:<HubLocals key={place} request={request} place={place}/>}
    </>}
  </section>
}
