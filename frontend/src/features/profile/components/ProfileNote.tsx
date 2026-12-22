import { useUiTranslation } from '@/shared/i18n/locale'
import BubbleTextarea from '../../../shared/ui/BubbleTextarea'
import UserAvatar from '../../../shared/ui/UserAvatar'
import { useCallback, useEffect, useRef, useState } from 'react'
import { MessageCircle, Plus, Trash2, X, LockKeyhole, Users, Globe, RefreshCw } from 'lucide-react'
import { useLatest } from '../../../shared/hooks/useLatest'
import { loadProfileNote, saveProfileNote, deleteProfileNote } from '../api/profile'
type Note = { content: string; visibility: 'friends'|'public'|'private'; version: string; createdAt: string; expiresAt: string }
type Props = { username: string; displayName?: string; owner?: boolean; refreshKey?: string; request: (path: string, init?: RequestInit) => Promise<Response> }
const dialogButton = 'inline-flex min-h-9 cursor-pointer items-center justify-center gap-1.5 rounded-[--spacing(2.5)] border border-border bg-card px-3 py-2 text-foreground disabled:opacity-50 profile-below-601:min-h-10.5'
const dialogBody = 'grid gap-3.5 p-5 profile-below-601:p-4.5'
const bubbleText = 'line-clamp-2 max-w-38.5 leading-normal [overflow-wrap:anywhere]'
const buttonText = 'inline-flex items-center justify-center gap-1.5 text-[length:--spacing(3.25)]'
// Keyed so a note, its draft and pending requests never carry over to another profile or relation.
export default function ProfileNote(props: Props) {
 return <ProfileNoteSession key={JSON.stringify([props.username, props.owner ?? false, props.refreshKey])} {...props} />
}
function ProfileNoteSession({ username, displayName = username, owner = false, request }: Props) {
  const trUi = useUiTranslation()

 const [note,setNote] = useState<Note|null>(null)
 const [loaded,setLoaded] = useState(false)
 const [error,setError] = useState('')
 const [draft,setDraft] = useState('')
 const [visibility,setVisibility] = useState<Note['visibility']>('friends')
 const [busy,setBusy] = useState(false)
 const [confirm,setConfirm] = useState(false)
 const dialog = useRef<HTMLDialogElement>(null)
 const trigger = useRef<HTMLButtonElement>(null)
 const apiRef = useLatest(request)
 const alive = useRef(false)
 const seq = useRef(0)
 const writing = useRef(false)
 const mutationRevision = useRef(0)
 const [now,setNow] = useState(() => Date.now())
 useEffect(()=>{
  const timer=window.setInterval(()=>setNow(Date.now()),30_000)
  return()=>window.clearInterval(timer)
 },[])
 const currentNote = note && Date.parse(note.expiresAt)>now ? note : null
 const count = Array.from(draft.trim()).length
 const load=useCallback((force=false)=>{
  const version=++seq.current
  return loadProfileNote(apiRef.current, username, owner, force).then(async response=>{
   if(!response.ok)throw new Error('Không tải được ghi chú.')
   const data=await response.json() as {note:Note|null}
   if(!alive.current||version!==seq.current)return
   setNote(data.note);setLoaded(true);setError('')
  }).catch(e=>{if(alive.current&&version===seq.current){setNote(null);setLoaded(true);setError(e instanceof Error?e.message:'Không tải được ghi chú.')}})
 },[apiRef,username,owner])
 useEffect(()=>{
  const reads=seq
  alive.current=true // set in the effect so StrictMode's second setup restores it
  void load()
  const visible=()=>{if(document.visibilityState==='visible'&&!writing.current)void load()}
  document.addEventListener('visibilitychange',visible)
  return()=>{alive.current=false;++reads.current;document.removeEventListener('visibilitychange',visible)}
 },[load])
 const expiresAt=note?.expiresAt
 useEffect(()=>{
  if(!expiresAt)return
  const timer=window.setTimeout(()=>setNote(null),Math.max(0,Date.parse(expiresAt)-Date.now()))
  return()=>window.clearTimeout(timer)
 },[expiresAt])
 async function publishOrDelete(remove=false) {
  if(writing.current||(!remove&&(count<1||count>60)))return
  const revision=++mutationRevision.current
  writing.current=true;setBusy(true);setError('');++seq.current
  try {
   const response=await (remove ? deleteProfileNote(apiRef.current, currentNote?.version) : saveProfileNote(apiRef.current, draft.trim(), visibility))
   const data=await response.json() as {note:Note|null;error?:string}
   if(!alive.current||revision!==mutationRevision.current)return
   if(!response.ok)throw new Error(data.error||'Chưa lưu được ghi chú. Hãy tải lại để kiểm tra.')
   setNote(data.note);setLoaded(true);setDraft('');setConfirm(false);dialog.current?.close()
  }catch(e){if(alive.current&&revision===mutationRevision.current)setError(e instanceof Error?e.message:'Chưa lưu được ghi chú. Hãy tải lại để kiểm tra.')}
  finally{if(revision===mutationRevision.current){writing.current=false;if(alive.current)setBusy(false)}}
 }
 if(!owner&&!currentNote)return null
 return <span className="profile-note absolute bottom-[calc(100%-10px)] left-1/2 z-4 block w-max max-w-47.5 [transform:translateX(-50%)] [.profile-avatar-editor>&]:left-0 [.profile-avatar-editor>&]:[transform:none]" onClick={e=>e.stopPropagation()}>
  {loaded&&<span className={'contents text-[length:var(--text-xs)]'+(currentNote?' font-medium':'')}><button ref={trigger} type="button" className={'profile-note-bubble relative flex min-h-12 max-w-47.5 cursor-pointer items-center justify-center gap-1 rounded-[--spacing(5.5)] border border-border bg-card px-4 py-2.75 [box-shadow:0_6px_20px_color-mix(in_srgb,var(--soco-text)_8%,transparent)] hover:border-primary after:absolute after:-bottom-1.5 after:left-[52%] after:size-3.25 after:rounded-sm after:bg-card after:content-[\'\'] after:[transform:rotate(45deg)] [.profile-avatar-editor>.profile-note_&]:after:left-7 '+(currentNote?'has-note text-foreground':'text-muted-foreground')}
   aria-label={currentNote?trUi("common.ui.viewNote"):trUi("profile.postNote")} title={currentNote?.content} disabled={busy}
   onClick={()=>{setConfirm(false);dialog.current?.showModal()}}>
   {currentNote?<span className={bubbleText}>{currentNote.content}</span>:<><Plus size={13}/><span className={bubbleText}>{error?trUi("profile.reloadNote"):trUi("profile.shareThoughts")}</span></>}
  </button></span>}
  <dialog ref={dialog} className="profile-note-dialog fixed inset-0 m-auto box-border max-h-[calc(100dvh-40px)] w-100 max-w-[calc(100vw-28px)] overflow-auto rounded-[--spacing(5.5)] border border-border bg-card p-0 text-left text-foreground [box-shadow:var(--soco-shadow)] backdrop:bg-[color-mix(in_srgb,var(--soco-text)_40%,transparent)] backdrop:backdrop-blur-[--spacing(0.75)]" aria-label={currentNote?trUi("common.note"):trUi("profile.postNote")}
   onClose={()=>trigger.current?.focus()} onCancel={e=>{if(busy)e.preventDefault()}}>
   <header className="flex items-center justify-between gap-2.5 border-b border-border p-5 profile-below-601:p-4.5"><div className="flex items-center gap-2.25 text-primary"><MessageCircle size={20}/><h2 className="m-0 text-[length:var(--text-lg)] text-foreground">{currentNote?trUi("common.note"):'Chia sẻ suy nghĩ'}</h2></div>
    <button type="button" className="inline-flex min-h-9 cursor-pointer items-center justify-center gap-1.5 rounded-[--spacing(2.5)] border-0 bg-background p-2 text-foreground disabled:opacity-50 profile-below-601:min-h-10.5" aria-label={trUi("common.ui.closeNote")} disabled={busy} onClick={()=>dialog.current?.close()}><X size={20}/></button></header>
   {currentNote?<div className={dialogBody}>
    <p className="m-0 whitespace-pre-wrap rounded-2xl bg-secondary p-4.5 text-[length:--spacing(5.5)] leading-[1.6] [overflow-wrap:anywhere]">{currentNote.content}</p>
    <small className="flex flex-wrap items-center gap-1.25 text-[length:--spacing(2.75)] text-muted-foreground">{currentNote.visibility==='friends'?<Users size={14}/>:currentNote.visibility==='private'?<LockKeyhole size={14}/>:<Globe size={14}/>}
     {currentNote.visibility==='friends'?trUi("contacts.friends"):currentNote.visibility==='private'?trUi("profile.onlyMe"):trUi("common.public")} · Tự hết hạn sau 24 giờ</small>
    {owner&&<div className="flex flex-wrap gap-2">
     {confirm&&<p className="m-0 w-full text-xs leading-[1.6]">Xóa ghi chú này? Bạn có thể đăng ghi chú mới sau đó.</p>}
     <button type="button" className={dialogButton+' first-of-type:text-danger'} disabled={busy} onClick={()=>confirm?void publishOrDelete(true):setConfirm(true)}><span className={buttonText}><Trash2 size={16}/>{busy?'Đang xóa…':confirm?trUi("common.deleteConfirm"):'Xóa ghi chú'}</span></button>
     {confirm&&<button type="button" className={dialogButton} disabled={busy} onClick={()=>setConfirm(false)}><span className={buttonText}>{trUi("common.keep")}</span></button>}
    </div>}
   </div>:owner&&<form className={dialogBody} onSubmit={e=>{e.preventDefault();void publishOrDelete()}}>
    <p className="m-0 text-[length:--spacing(3.25)] leading-[1.6] text-muted-foreground">Một suy nghĩ nhỏ, một ngày mới. Ghi chú hiển thị trong 24 giờ.</p>
    <div className="profile-note-compose flex flex-col items-center gap-3.5 pt-3 pb-1.5">
     <div className="mr-10 flex max-w-[calc(100%-40px)] justify-center"><BubbleTextarea aria-label={trUi("chat.noteContent")} placeholder={trUi("profile.shareThoughts")} value={draft} disabled={busy} onChange={e=>setDraft(e.target.value)} autoFocus /></div>
     <span className="flex shrink-0 rounded-full [box-shadow:0_4px_18px_color-mix(in_srgb,var(--soco-text)_5%,transparent)]"><UserAvatar username={username} name={displayName} className="profile-note-compose-avatar ml-0 size-28 shrink-0 rounded-full border-3 border-card" /></span>
     <span className={'m-0 text-center text-[length:--spacing(3.25)] '+(count>60?'text-danger':'text-muted-foreground')}>{count}/60</span>
    </div>
    <label className="flex flex-wrap items-center gap-1.75 text-[length:var(--text-xs)]"><Users size={16}/><span>Ai có thể xem?</span>
     <span className="ml-auto flex max-w-full profile-below-601:text-base"><select className="min-h-9 max-w-full rounded-[--spacing(2.25)] border border-border bg-white p-1.5 text-foreground" aria-label={trUi("common.ui.noteAudience")} value={visibility} disabled={busy} onChange={e=>setVisibility(e.target.value as Note['visibility'])}>
      <option value="friends">{trUi("contacts.friends")}</option><option value="public">{trUi("common.public")}</option><option value="private">{trUi("profile.onlyMe")}</option>
     </select></span></label>
    <button type="submit" className="profile-note-publish inline-flex min-h-10.5 cursor-pointer items-center justify-center rounded-[--spacing(2.5)] border-0 bg-primary px-3 py-2 text-white disabled:opacity-50" disabled={busy||!loaded||!!error||count<1||count>60}><span className="text-[length:--spacing(3.25)] font-semibold">{trUi("profile.postNote")}</span></button>
   </form>}
   {error&&<div className="grid gap-2.5 px-5 pb-5 text-[length:var(--text-xs)] leading-[1.6] text-danger" role="alert"><span>{error}</span><button type="button" className={dialogButton} disabled={busy} onClick={()=>void load(true)}><span className={buttonText}><RefreshCw size={14}/>{trUi("profile.reloadNote")}</span></button></div>}
  </dialog>
 </span>
}