import {useState} from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { Button } from '@/shared/ui/button'
import { useUiTranslation } from '@/shared/i18n/locale'
import { placeUrl } from '@/shared/api/places'
import type { ApiRequest } from '@/shared/types/api'
import { hubAccept, hubAnswer, hubBlock, hubCancel, hubDeleteAnswer, hubHelpful, hubJoin, hubMembers, hubReplies, hubReport, hubVisibility, hubChat, type HubEntry } from '../api/travelCommunity'
import { useHubAction, useHubPage, useHubRead } from '../hooks/useHubRead'
import { HubError, HubField, HubStatus, hubField, hubPanel } from './HubControls'

export function HubPerson({request,username,userId,chat=false,blocked}:{request:ApiRequest;username:string;userId:number;chat?:boolean;blocked:()=>void}) {
  const t=useUiTranslation(), navigate=useNavigate()
  const action=useHubAction()
  return <div className="flex min-w-0 flex-wrap items-center gap-2 text-sm">
    <Link className="min-w-0 wrap-anywhere font-medium text-primary" to={'/users/'+encodeURIComponent(username)}>@{username}</Link>
    {chat&&<Button size="sm" variant="outline" disabled={action.busy} onClick={()=>{let id=0;void action.run(async()=>{id=(await hubChat(request,username)).id},()=>navigate('/?conversation='+id))}}>{t('chat.message')}</Button>}
    <Button size="sm" variant="ghost" disabled={action.busy} onClick={()=>{if(window.confirm(t('discover.hubBlockConfirm')))void action.run(()=>hubBlock(request,userId),blocked)}}>{t('discover.hubBlock')}</Button>
    <HubError failed={action.failed}/>
  </div>
}
function Report({request,id,type}:{request:ApiRequest;id:number;type:'travel_entry'|'travel_reply'}) {
  const t=useUiTranslation()
  const [open,setOpen]=useState(false),[reason,setReason]=useState(''),[sent,setSent]=useState(false)
  const action=useHubAction()
  if(sent)return <small role="status">{t('discover.placeSent')}</small>
  return <div className="grid gap-2">
    <Button size="sm" variant="ghost" className="justify-self-start" aria-expanded={open} onClick={()=>setOpen(v=>!v)}>{t('discover.hubReport')}</Button>
    {open&&<form className="grid gap-2" onSubmit={e=>{e.preventDefault();void action.run(()=>hubReport(request,type,id,reason.trim()),()=>setSent(true))}}>
      <HubField label={t('discover.hubReason')}><textarea className={hubField} value={reason} minLength={5} maxLength={500} required onChange={e=>setReason(e.target.value)}/></HubField>
      <Button type="submit" disabled={action.busy||reason.trim().length<5}>{t('discover.hubReport')}</Button><HubError failed={action.failed}/>
    </form>}
  </div>
}
function Answers({request,entry,onChange}:{request:ApiRequest;entry:HubEntry;onChange:()=>void}) {
  const t=useUiTranslation()
  const page=useHubPage((before,signal)=>hubReplies(request,entry.id,before,signal),item=>item.id)
  const [body,setBody]=useState(''),[draft,setDraft]=useState<{key:string;body:string}|null>(null)
  const action=useHubAction()
  function send(){const next=draft??{key:crypto.randomUUID(),body:body.trim()};setDraft(next);void action.run(()=>hubAnswer(request,entry.id,next.key,next.body),()=>{setBody('');setDraft(null);page.reload()})}
  return <section className="grid gap-3 border-t border-border pt-3">
    {page.items.map(a=><article key={a.id} className="grid gap-2 rounded-xl bg-secondary p-3">
      {a.mine?<strong>@{a.username}</strong>:<HubPerson request={request} username={a.username} userId={a.userId} blocked={onChange}/>}
      {a.helpful&&<strong className="text-sm text-primary">{t('discover.hubHelpful')}</strong>}
      <p className="whitespace-pre-wrap wrap-anywhere text-sm">{a.body}</p>
      <div className="flex flex-wrap gap-2">
        {entry.owner&&!a.mine&&!entry.cancelled&&<Button size="sm" variant="outline" disabled={action.busy} onClick={()=>void action.run(()=>hubHelpful(request,entry.id,a.id,!a.helpful),page.reload)}>{t(a.helpful?'discover.hubUnhelpful':'discover.hubMarkHelpful')}</Button>}
        {a.mine?<Button size="sm" variant="outline" disabled={action.busy} onClick={()=>{if(window.confirm(t('discover.hubCancelConfirm')))void action.run(()=>hubDeleteAnswer(request,entry.id,a.id),page.reload)}}>{t('discover.hubDelete')}</Button>:<Report request={request} type="travel_reply" id={a.id}/>}
      </div>
    </article>)}
    <HubStatus {...page} count={page.items.length}/>
    {entry.published&&!entry.cancelled&&<form className="grid gap-2" onSubmit={e=>{e.preventDefault();send()}}>
      <HubField label={t('discover.hubAnswer')}><textarea className={hubField} value={body} required maxLength={2000} disabled={action.busy||!!draft} onChange={e=>setBody(e.target.value)}/></HubField>
      <div className="flex flex-wrap gap-2"><Button type="submit" disabled={action.busy||!body.trim()}>{t(draft?'common.retry':'discover.hubAnswer')}</Button>
        {draft&&action.failed&&<Button type="button" variant="outline" onClick={()=>{if(window.confirm(t('discover.hubAbandon')))setDraft(null)}}>{t('discover.hubEditDraft')}</Button>}</div>
    </form>}
    <HubError failed={action.failed}/>
  </section>
}
function Members({request,entry,onChange}:{request:ApiRequest;entry:HubEntry;onChange:()=>void}) {
  const t=useUiTranslation()
  const list=useHubRead(signal=>hubMembers(request,entry.id,signal))
  const action=useHubAction()
  return <section className="grid gap-2 border-t border-border pt-3">
    <p className="text-xs text-muted-foreground">{t('discover.hubRosterPrivacy')}</p>
    {!list.data&&<HubStatus status={list.failed?'error':'loading'} count={0} retry={list.reload} more={()=>{}}/>}
    {list.data?.length===0&&<p className="text-sm text-muted-foreground">{t('discover.hubEmpty')}</p>}
    {list.data?.map(member=><article key={member.userId} className="grid gap-2 rounded-xl bg-secondary p-3">
      <HubPerson request={request} username={member.username} userId={member.userId} chat={member.accepted&&!entry.cancelled&&entry.published} blocked={onChange}/>
      <small>{t(member.accepted?'discover.hubAccepted':'discover.hubPending')}</small>
      <div className="flex flex-wrap gap-2">
        {!member.accepted&&!entry.cancelled&&entry.published&&<Button size="sm" disabled={action.busy} onClick={()=>void action.run(()=>hubAccept(request,entry.id,member.userId,true),list.reload)}>{t('discover.hubAccept')}</Button>}
        <Button size="sm" variant="outline" disabled={action.busy} onClick={()=>{if(window.confirm(t('discover.hubCancelConfirm')))void action.run(()=>hubAccept(request,entry.id,member.userId,false),list.reload)}}>{t('discover.hubRemove')}</Button>
      </div>
    </article>)}
    <HubError failed={action.failed}/>
  </section>
}
export default function HubEntryCard({request,entry,onChange}:{request:ApiRequest;entry:HubEntry;onChange:()=>void}) {
  const t=useUiTranslation(),[open,setOpen]=useState(false),action=useHubAction()
  const active=entry.published&&!entry.cancelled&&(!entry.endDate||entry.endDate>=new Date().toISOString().slice(0,10))
  return <article className={hubPanel}>
    <div className="flex min-w-0 flex-wrap items-center gap-2 text-xs text-muted-foreground">
      <Link className="text-primary" to={placeUrl(entry.placeId)}>{entry.placeName}</Link>
      <Link className="text-primary" to={'/discover?'+new URLSearchParams({tab:'topics',topic:entry.topicKey})}># {entry.topic}</Link>
      <span>{entry.cancelled?t('discover.hubCancelled'):entry.published?t('discover.hubPublic'):t('discover.hubPrivate')}</span>
    </div>
    <h3 className="text-lg font-semibold wrap-anywhere">{entry.title}</h3>
    <p className="whitespace-pre-wrap wrap-anywhere text-sm">{entry.body}</p>
    {entry.startDate&&<p className="text-sm text-muted-foreground"><time dateTime={entry.startDate}>{entry.startDate}</time> – <time dateTime={entry.endDate}>{entry.endDate}</time></p>}
    {entry.owner?<strong className="text-sm">@{entry.username}</strong>:<HubPerson request={request} username={entry.username} userId={entry.userId} chat={active&&entry.joined==='accepted'} blocked={onChange}/>}
    <div className="flex flex-wrap items-center gap-2">
      {entry.kind==='question'?<Button size="sm" variant="outline" aria-expanded={open} onClick={()=>setOpen(v=>!v)}>{t('discover.hubAnswers')} · {entry.count}</Button>:
        <><small className="text-muted-foreground">{t('discover.hubCapacity')}: {entry.count}/{entry.capacity}</small>
          {entry.joined&&<small>{t(entry.joined==='accepted'?'discover.hubAccepted':'discover.hubPending')}</small>}
          {entry.owner?<Button size="sm" variant="outline" aria-expanded={open} onClick={()=>setOpen(v=>!v)}>{t('discover.hubRoster')}</Button>:
          (active||!!entry.joined)&&<Button size="sm" disabled={action.busy||(!entry.joined&&entry.kind==='event'&&entry.count>=entry.capacity)} onClick={()=>void action.run(()=>hubJoin(request,entry.id,!entry.joined),onChange)}>{t(entry.joined?'discover.hubLeave':entry.kind==='companion'?'discover.hubRequest':'discover.hubRegister')}</Button>}
        </>}
      {entry.owner&&!entry.cancelled&&<>
        <Button size="sm" variant="outline" disabled={action.busy} onClick={()=>{if(!entry.published||window.confirm(t('discover.hubRevokeConfirm')))void action.run(()=>hubVisibility(request,entry.id,!entry.published),onChange)}}>{t(entry.published?'discover.hubHide':'discover.hubPublish')}</Button>
        <Button size="sm" variant="outline" disabled={action.busy} onClick={()=>{if(window.confirm(t('discover.hubCancelConfirm')))void action.run(()=>hubCancel(request,entry.id),onChange)}}>{t('discover.hubCancel')}</Button>
      </>}
      {!entry.owner&&<Report request={request} type="travel_entry" id={entry.id}/>}
    </div>
    <HubError failed={action.failed}/>
    {open&&entry.kind==='question'&&<Answers request={request} entry={entry} onChange={onChange}/>}
    {open&&entry.kind!=='question'&&entry.owner&&<Members request={request} entry={entry} onChange={onChange}/>}
  </article>
}