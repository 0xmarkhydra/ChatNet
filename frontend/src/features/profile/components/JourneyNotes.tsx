import { useState } from 'react'
import { CalendarDays, Lock, NotebookPen, Globe2 } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { SearchField } from '@/shared/ui/search-field'
import { useUiTranslation, useUiLocale, formatUiDate } from '@/shared/i18n/locale'
import { TravelRequestError } from '../api/travelPassport'
import type { ProfileRequest } from '../api/profile'
import { notePath, readNotes, writeTravelResource, type JournalNote } from '../api/travelResources'
import { useTravelDraft } from '../hooks/useTravelDraft'
import { useTravelResources, useTravelMutation } from '../hooks/useTravelResources'
import { PageState } from './TravelResources'

const field='grid gap-1 text-ui-label font-medium'
const input='min-h-control-touch w-full min-w-0 rounded-ui-md border border-border bg-card px-3 py-2 text-foreground'
export default function JourneyNotes({username,request,compact=false,onShow,readOnly=false}:{
  username:string;request:ProfileRequest;compact?:boolean;onShow?:()=>void;readOnly?:boolean
}){
  const t=useUiTranslation(),locale=useUiLocale()
  const data=useTravelResources((signal,after)=>readNotes(request,username,signal,after), undefined, 'journal')
  const mutation=useTravelMutation(data.reload)
  const [draft,setDraft,draftError]=useTravelDraft<JournalNote>('note:'+username,!readOnly)
  const [conflict,setConflict]=useState(false)
  const [selectedId,setSelectedId]=useState<string|null>(null)
  const [query,setQuery]=useState('')
  const [remove,setRemove]=useState<{id:string;version:string}|null>(null)
  const start=()=>{setConflict(false);setDraft({id:crypto.randomUUID(),day:new Date().toISOString().slice(0,10),note:'',shared:false,updatedAt:'new'})}
  const entries=[...data.items].filter(n=>!readOnly||n.shared).sort((a,b)=>b.day.localeCompare(a.day))
  const filtered = entries.filter(n => !query.trim() || n.note.toLocaleLowerCase(locale).includes(query.trim().toLocaleLowerCase(locale)))
  const selected = filtered.find(n => n.id === selectedId) ?? filtered[0]
  const displayed = compact ? entries.slice(0,2) : selected ? [selected] : []
  async function writeNote(id:string, version:string, value:unknown|null, signal:AbortSignal){
    try { await writeTravelResource(request,notePath(id,version),value,signal) }
    catch(err){if(err instanceof TravelRequestError&&err.status===409&&!signal.aborted){setConflict(true);setRemove(null);data.reload()}throw err}
  }
  function save(){
    if(!draft?.updatedAt||conflict||mutation.busy)return
    const {updatedAt,...value}=draft
    void mutation.run(signal=>writeNote(draft.id,updatedAt,value,signal),()=>{setConflict(false);setDraft(null)})
  }
  return <section className="grid min-w-0 gap-3 rounded-ui-lg border border-border bg-card p-4">
    <header className="flex flex-wrap items-center justify-between gap-2">
      <h2 className="flex items-center gap-2 text-ui-section font-bold"><NotebookPen/>{t('profile.travelNotes')}</h2>
      {!readOnly&&<Button disabled={mutation.busy||!!draft} onClick={start}>{t('profile.travelWrite')}</Button>}
      {compact&&onShow&&<Button variant="ghost" onClick={onShow}>{t('profile.travelViewAll')}</Button>}
    </header>
    {!readOnly&&draft&&<form className="grid gap-2" onSubmit={e=>{e.preventDefault();save()}}>
      <label className={field}>{t('profile.previewDay')}<input type="date" min="1900-01-01" max="2100-12-31" required className={input} disabled={mutation.busy} value={draft.day} onChange={e=>setDraft({...draft,day:e.target.value})}/></label>
      <label className={field}>{t('profile.travelNotes')}<textarea required maxLength={2000} className={input+' min-h-32'} disabled={mutation.busy} value={draft.note} onChange={e=>setDraft({...draft,note:e.target.value})}/></label>
      <label className="flex items-center gap-2"><input type="checkbox" checked={draft.shared} disabled={mutation.busy} onChange={e=>setDraft({...draft,shared:e.target.checked})}/>{t('profile.travelShareNote')}</label>
      <div className="flex flex-wrap justify-end gap-2"><Button type="button" variant="outline" disabled={mutation.busy} onClick={()=>{setConflict(false);setDraft(null)}}>{t('common.cancel')}</Button><Button type="submit" disabled={mutation.busy||conflict||!draft.updatedAt||!draft.note.trim()}>{t('common.save')}</Button></div>
    </form>}
    {(conflict||(draft&&!draft.updatedAt))?<p role="alert">{t('profile.travelNoteConflict')}</p>:(mutation.error||draftError)&&<p role="alert">{t('profile.tripWriteFailed')}</p>}
    {!compact && <SearchField aria-label={t('profile.travelSearch')} placeholder={t('profile.travelSearch')} value={query} onValueChange={setQuery}/>}
    <div className={compact?'grid min-w-0 gap-3':'grid min-w-0 items-start gap-3 @journey-notes-split:grid-cols-[minmax(0,1fr)_minmax(0,1.7fr)]'}>
    {!compact && filtered.length>0 && <div className="grid min-w-0 gap-2" aria-label={t('profile.travelNotes')}>
      {filtered.map(n=><button type="button" key={n.id} aria-pressed={selected?.id===n.id} onClick={()=>setSelectedId(n.id)} className={`grid min-w-0 cursor-pointer gap-2 rounded-ui-md border p-3 text-start text-foreground ${selected?.id===n.id?'border-primary bg-accent':'border-border-subtle bg-card hover:bg-muted'}`}>
        <span className="flex items-center justify-between gap-2 text-ui-caption text-muted-foreground"><time dateTime={n.day}>{formatUiDate(n.day,locale,{dateStyle:'medium',timeZone:'UTC'})}</time>{n.shared?<Globe2 size={15} aria-hidden="true"/>:<Lock size={15} aria-hidden="true"/>}</span>
        <strong className="line-clamp-2 wrap-anywhere text-ui-body">{n.note}</strong>
      </button>)}
    </div>}
    {displayed.map(n=><article key={n.id} className="grid min-w-0 content-start gap-3 rounded-ui-lg border border-border-subtle bg-background p-4">
      <div className="flex flex-wrap justify-between gap-2 text-ui-caption text-muted-foreground"><time dateTime={n.day} className="flex items-center gap-2"><CalendarDays size={16}/>{formatUiDate(n.day,locale,{dateStyle:'long',timeZone:'UTC'})}</time><span className="flex items-center gap-1">{n.shared?<Globe2 size={14}/>:<Lock size={14}/>} {t(n.shared?'profile.travelSharedCollection':'profile.passportPrivate')}</span></div>
      <p className={`m-0 whitespace-pre-wrap wrap-anywhere leading-relaxed ${compact?'line-clamp-3':'min-h-32'}`}>{n.note}</p>
      {!readOnly&&<div className="flex flex-wrap gap-2"><Button variant="outline" disabled={mutation.busy||!!draft||!n.updatedAt} onClick={()=>{setConflict(false);setDraft(n)}}>{t('common.edit')}</Button>{remove?.id===n.id?<><Button variant="outline" onClick={()=>setRemove(null)}>{t('common.cancel')}</Button><Button variant="destructive" disabled={mutation.busy||!n.updatedAt} onClick={()=>{const version=remove?.version;if(version)void mutation.run(signal=>writeNote(n.id,version,null,signal),()=>{setConflict(false);setRemove(null)})}}>{t('common.confirm')}</Button></>:<Button variant="outline" disabled={mutation.busy||!n.updatedAt} onClick={()=>{if(n.updatedAt)setRemove({id:n.id,version:n.updatedAt})}}>{t('profile.travelRemove')}</Button>}</div>}
    </article>)}
    </div>
    {!compact && entries.length>0 && !filtered.length && <p className="m-0 text-ui-label text-muted-foreground">{t('profile.travelNoResults')}</p>}
    <PageState data={data}/>
  </section>
}