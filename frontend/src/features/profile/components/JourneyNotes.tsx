import { useState } from 'react'
import { NotebookPen } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { useUiTranslation, useUiLocale, formatUiDate } from '@/shared/i18n/locale'
import { localValues } from './JourneyPlaces'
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
  const data=useTravelResources((signal,after)=>readNotes(request,username,signal,after))
  const mutation=useTravelMutation(data.reload)
  const [draft,setDraft,draftError]=useTravelDraft<JournalNote>('note:'+username,!readOnly)
  const [legacy,setLegacy]=useState(()=>readOnly?[]:localValues('travel:notes:'+username))
  const [remove,setRemove]=useState<string|null>(null)
  const start=()=>setDraft({id:crypto.randomUUID(),day:new Date().toISOString().slice(0,10),note:'',shared:false})
  const entries=[...data.items].filter(n=>!readOnly||n.shared).sort((a,b)=>b.day.localeCompare(a.day))
  function importNote(){
    if(!legacy.length)return
    // Import one at a time into a normal, editable private draft. Remove the old
    // copy only after confirmed save; never automatically share old notes.
    setDraft({id:crypto.randomUUID(),day:new Date().toISOString().slice(0,10),note:legacy[0],shared:false})
  }
  function save(){
    if(!draft)return
    void mutation.run(signal=>writeTravelResource(request,notePath(draft.id),draft,signal),()=>{
      if(legacy[0]===draft.note){const rest=legacy.slice(1);try{localStorage.setItem('travel:notes:'+username,JSON.stringify(rest));setLegacy(rest)}catch{/* keep original if storage fails */}}
      setDraft(null)
    })
  }
  return <section className="grid min-w-0 gap-3 rounded-ui-lg border border-border bg-card p-4">
    <header className="flex flex-wrap items-center justify-between gap-2">
      <h2 className="flex items-center gap-2 text-ui-section font-bold"><NotebookPen/>{t('profile.travelNotes')}</h2>
      {!readOnly&&<Button disabled={mutation.busy||!!draft} onClick={start}>{t('profile.travelWrite')}</Button>}
      {compact&&onShow&&<Button variant="ghost" onClick={onShow}>{t('profile.travelViewAll')}</Button>}
    </header>
    {!readOnly&&legacy.length>0&&!draft&&<Button variant="outline" onClick={importNote}>{t('profile.travelImportNote')}</Button>}
    {!readOnly&&draft&&<form className="grid gap-2" onSubmit={e=>{e.preventDefault();save()}}>
      <label className={field}>{t('profile.previewDay')}<input type="date" min="1900-01-01" max="2100-12-31" required className={input} disabled={mutation.busy} value={draft.day} onChange={e=>setDraft({...draft,day:e.target.value})}/></label>
      <label className={field}>{t('profile.travelNotes')}<textarea required maxLength={2000} className={input+' min-h-32'} disabled={mutation.busy} value={draft.note} onChange={e=>setDraft({...draft,note:e.target.value})}/></label>
      <label className="flex items-center gap-2"><input type="checkbox" checked={draft.shared} disabled={mutation.busy} onChange={e=>setDraft({...draft,shared:e.target.checked})}/>{t('profile.travelShareNote')}</label>
      <div className="flex flex-wrap justify-end gap-2"><Button type="button" variant="outline" disabled={mutation.busy} onClick={()=>setDraft(null)}>{t('common.cancel')}</Button><Button type="submit" disabled={mutation.busy||!draft.note.trim()}>{t('common.save')}</Button></div>
    </form>}
    {(mutation.error||draftError)&&<p role="alert">{t('profile.tripWriteFailed')}</p>}
    {(compact?entries.slice(0,2):entries).map(n=><article key={n.id} className="grid gap-2 rounded-ui-md border border-border p-3">
      <div className="flex flex-wrap justify-between gap-2 text-ui-caption text-muted-foreground"><time dateTime={n.day}>{formatUiDate(n.day,locale,{dateStyle:'medium',timeZone:'UTC'})}</time><span>{t(n.shared?'profile.travelSharedCollection':'profile.passportPrivate')}</span></div>
      <p className="m-0 whitespace-pre-wrap wrap-anywhere">{n.note}</p>
      {!readOnly&&<div className="flex flex-wrap gap-2"><Button variant="outline" disabled={mutation.busy||!!draft} onClick={()=>setDraft(n)}>{t('common.edit')}</Button>{remove===n.id?<><Button variant="outline" onClick={()=>setRemove(null)}>{t('common.cancel')}</Button><Button variant="destructive" disabled={mutation.busy} onClick={()=>void mutation.run(signal=>writeTravelResource(request,notePath(n.id),null,signal),()=>setRemove(null))}>{t('common.confirm')}</Button></>:<Button variant="outline" disabled={mutation.busy} onClick={()=>setRemove(n.id)}>{t('profile.travelRemove')}</Button>}</div>}
    </article>)}
    <PageState data={data}/>
  </section>
}
