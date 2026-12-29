import {useState} from 'react'
import {Link,useNavigate} from 'react-router-dom'
import {Button} from '@/shared/ui/button'
import {useUiTranslation} from '@/shared/i18n/locale'
import type {ApiRequest} from '@/shared/types/api'
import {feedPostPath} from '@/shared/utils/feedPostPath'
import {hubCreateGroup,hubGroups,hubJoinGroup,hubLocals,hubLocalPreference,setHubLocalPreference,type HubGroup} from '../api/travelCommunity'
import {useHubAction,useHubPage,useHubRead} from '../hooks/useHubRead'
import {HubError,HubField,HubStatus,hubField,hubPanel} from './HubControls'
import {HubPerson} from './HubEntryCard'
import type {HubOptions} from './HubEntryEditor'

function GroupCard({request,group,reload}:{request:ApiRequest;group:HubGroup;reload:()=>void}) {
  const t=useUiTranslation(),navigate=useNavigate(),action=useHubAction()
  async function join(){let result:Awaited<ReturnType<typeof hubJoinGroup>>|undefined
    await action.run(async()=>{result=await hubJoinGroup(request,group.id)},()=>{if(result?.status==='member')navigate('/?conversation='+result.conversationId);else reload()})
  }
  return <article className={hubPanel}>
    <h3 className="font-semibold wrap-anywhere">{group.name}</h3>
    <p className="text-sm text-muted-foreground">{group.placeName} {group.topic&&'# '+group.topic}</p>
    {group.description&&<p className="text-sm whitespace-pre-wrap wrap-anywhere">{group.description}</p>}
    {group.membership==='member'?<Button size="sm" onClick={()=>navigate('/?conversation='+group.id)}>{t('chat.message')}</Button>:group.membership==='pending'?<p className="text-sm">{t('discover.hubPending')}</p>:<Button size="sm" disabled={action.busy} onClick={()=>void join()}>{t('discover.hubRequest')}</Button>}
    <HubError failed={action.failed}/>
  </article>
}
export function HubGroups({request,place,q,options}:{request:ApiRequest;place:string;q:string;options:HubOptions}){
  const t=useUiTranslation(),navigate=useNavigate(),action=useHubAction()
  const page=useHubPage(async(before,signal)=>{const items=await hubGroups(request,q,place,before,signal);return {items,hasMore:items.length===30}},item=>item.id)
  const [open,setOpen]=useState(false),[name,setName]=useState(''),[description,setDescription]=useState(''),[topic,setTopic]=useState(''),[destination,setDestination]=useState(place),[published,setPublished]=useState(false)
  async function create(){let result:Awaited<ReturnType<typeof hubCreateGroup>>|undefined
    await action.run(async()=>{result=await hubCreateGroup(request,{name:name.trim(),description:description.trim(),topic,placeId:destination,visibility:published?'public':'private'})},()=>{if(result)navigate('/?conversation='+result.id)})
  }
  return <section className="grid gap-3"><Button variant="outline" onClick={()=>setOpen(v=>!v)}>{t('discover.hubGroupCreate')}</Button>
    {open&&<form className={hubPanel} onSubmit={e=>{e.preventDefault();void create()}}>
      <HubField label={t('discover.hubGroupName')}><input required maxLength={80} className={hubField} value={name} disabled={action.busy} onChange={e=>setName(e.target.value)}/></HubField>
      <HubField label={t('discover.hubBody')}><textarea maxLength={500} className={hubField} value={description} disabled={action.busy} onChange={e=>setDescription(e.target.value)}/></HubField>
      <HubField label={t('discover.places')}><select required className={hubField} value={destination} disabled={action.busy} onChange={e=>setDestination(e.target.value)}><option value="">{t('discover.hubChoose')}</option>{options.places.map(p=><option key={p.id} value={p.id}>{p.name}</option>)}</select></HubField>
      <HubField label={t('feed.topicDestination')}><select required className={hubField} value={topic} disabled={action.busy} onChange={e=>setTopic(e.target.value)}><option value="">{t('discover.hubChoose')}</option>{options.topics.map(p=><option key={p.key} value={p.name}>{p.name}</option>)}</select></HubField>
      <label className="flex items-center gap-2"><input type="checkbox" checked={published} disabled={action.busy} onChange={e=>setPublished(e.target.checked)}/>{t('discover.hubPublish')}</label>
      <Button type="submit" disabled={action.busy||!name.trim()||!destination||!topic}>{t('discover.hubGroupCreate')}</Button>
      <HubError failed={action.failed}/>{action.failed&&<p className="text-sm">{t('discover.hubGroupRetry')}</p>}
    </form>}
    {page.items.map(group=><GroupCard key={group.id} request={request} group={group} reload={page.reload}/>)}<HubStatus {...page} count={page.items.length}/>
  </section>
}
function LocalList({request,place}:{request:ApiRequest;place:string}){
  const t=useUiTranslation()
  const page=useHubPage((before,signal)=>hubLocals(request,place,before,signal),item=>item.userId)
  return <section className="grid gap-3">{page.items.map(person=><article key={person.userId} className={hubPanel}>
    <HubPerson request={request} username={person.username} userId={person.userId} blocked={page.reload}/>
    <p className="text-sm text-muted-foreground">{t('discover.hubEvidence')}: {person.posts}</p>
    <Link className="text-sm text-primary underline" to={feedPostPath(person.examplePost)}>{t('discover.hubViewPost')}</Link>
  </article>)}<HubStatus {...page} count={page.items.length}/></section>
}
export function HubLocals({request,place}:{request:ApiRequest;place:string}){
  const t=useUiTranslation(),pref=useHubRead(signal=>hubLocalPreference(request,signal)),action=useHubAction()
  return <section className="grid gap-3"><div className={hubPanel}><p className="text-sm">{t('discover.hubExperienceHint')}</p>
    {!pref.data?<HubStatus status={pref.failed?'error':'loading'} count={0} retry={pref.reload} more={()=>{}}/>:<label className="flex items-start gap-2 text-sm"><input type="checkbox" disabled={action.busy} checked={pref.data.enabled} onChange={e=>void action.run(()=>setHubLocalPreference(request,e.target.checked),pref.reload)}/>{t('discover.hubLocalConsent')}</label>}
    <HubError failed={action.failed}/></div>
    {place?<LocalList key={place} request={request} place={place}/>:<p className="text-sm text-muted-foreground">{t('discover.hubNoPlace')}</p>}
  </section>
}