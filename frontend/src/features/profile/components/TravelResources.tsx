import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { Bookmark, CalendarDays, MapPin, Plus, Route } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { JourneyCardsSkeleton, JourneyLoading } from './JourneyLoading'
import { placeUrl } from '@/shared/api/places'
import { feedPostPath } from '@/shared/utils/feedPostPath'
import { formatUiDate, formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { useLatest } from '@/shared/hooks/useLatest'
import type { ProfileRequest } from '../api/profile'
import type { TravelTrip } from '../api/travelPassport'
import { ownCollectionPath, stagePath, readCollections, readCollectionItems, readStages, readTravelChoices, writeTravelResource, type Collection, type CollectionItem, type TripStage, type TravelReference } from '../api/travelResources'
import { attachmentRequestBody, type MediaAttachment } from '@/shared/utils/media'
import { useTravelDraft } from '../hooks/useTravelDraft'
import { useTravelResources, useTravelMutation, travelOfflinePrefix, clearTravelOffline } from '../hooks/useTravelResources'

const field = 'grid min-w-0 gap-1 text-ui-label font-medium'
const input = 'min-h-control-touch w-full min-w-0 rounded-ui-md border border-border bg-card px-3 py-2 text-foreground'
const emptyReference = { placeId: null, postId: null }
export function Choices({ request, value, onChange, disabled, placesOnly=false }: { request: ProfileRequest; value: TravelReference; onChange: (v: TravelReference) => void; disabled: boolean; placesOnly?:boolean }) {
  const t = useUiTranslation()
  const api = useLatest(request)
  const [choices, setChoices] = useState<Awaited<ReturnType<typeof readTravelChoices>> | null>(null)
  const [error, setError] = useState(false)
  const [retry, setRetry] = useState(0)
  useEffect(() => {
    const abort = new AbortController()
    void readTravelChoices(api.current, abort.signal, placesOnly).then(result => {
      if (!abort.signal.aborted) setChoices(result)
    }).catch(() => { if (!abort.signal.aborted) setError(true) })
    return () => abort.abort()
  }, [api, retry, placesOnly])
  return <div className="grid gap-2">
    {!choices && !error && <p role="status">{t('common.loading')}</p>}
    {error && <Button type="button" variant="outline" onClick={() => { setError(false); setRetry(n => n + 1) }}>{t('common.retry')}</Button>}
    <label className={field}>{t('profile.travelPlaces')}
      <select className={input} disabled={disabled || !choices} value={value.placeId ?? ''} onChange={e => onChange({ ...value, placeId: e.target.value || null })}>
        <option value="">{t('profile.travelSelectPlace')}</option>
        {value.placeId && !choices?.places.some(p => p.id === value.placeId) && <option value={value.placeId}>{value.placeId}</option>}
        {choices?.places.map(p => <option key={p.id} value={p.id}>{p.saved ? '★ ' : ''}{p.name}</option>)}
      </select>
    </label>
    {!placesOnly&&<label className={field}>{t('profile.travelSavedPosts')}
      <select className={input} disabled={disabled || !choices} value={value.postId ?? ''} onChange={e => onChange({ ...value, postId: e.target.value ? Number(e.target.value) : null })}>
        <option value="">{t('profile.travelSelectPost')}</option>
        {value.postId != null && !choices?.posts.some(p => p.id === value.postId) && <option value={value.postId}>{value.postId}</option>}
        {choices?.posts.map(p => <option key={p.id} value={p.id}>{p.content.trim().slice(0, 100) || p.id}</option>)}
      </select>
    </label>}
  </div>
}
export function ReferenceLinks({ item }: { item: CollectionItem }) {
  const t = useUiTranslation()
  return <div className="flex flex-wrap gap-2 text-ui-label">
    {item.placeId && <Link className="text-primary underline" to={placeUrl(item.placeId)}>{item.placeName || item.placeId}</Link>}
    {item.postId != null && <Link className="text-primary underline" to={feedPostPath(item.postId)}>{t('profile.travelOpenPost')} · {item.postId}</Link>}
  </div>
}
export function PageState({ data }: { data: ReturnType<typeof useTravelResources> }) {
  const t = useUiTranslation()
  return <>
    {data.loading && (data.items.length === 0 ? <JourneyLoading><JourneyCardsSkeleton kind="rows" count={2}/></JourneyLoading> : <p role="status">{t('common.loading')}</p>)}
    {data.offline && <p role="status">{t('profile.travelOffline')}</p>}
    {data.error && <div role="alert"><p>{t('profile.travelUnavailable')}</p><Button variant="outline" onClick={data.reload}>{t('common.retry')}</Button></div>}
    {!data.loading && !data.error && data.items.length === 0 && <p className="text-muted-foreground">{t('profile.travelNoResults')}</p>}
    {data.cursor && !data.error && <Button variant="outline" disabled={data.loading} onClick={() => void data.more()}>{t('profile.travelViewAll')}</Button>}
  </>
}
function DeleteAction({ disabled, onDelete }: { disabled: boolean; onDelete: () => void }) {
  const t = useUiTranslation()
  const [confirm, setConfirm] = useState(false)
  return confirm ? <div className="flex flex-wrap gap-2">
    <Button variant="outline" disabled={disabled} onClick={() => setConfirm(false)}>{t('common.cancel')}</Button>
    <Button variant="destructive" disabled={disabled} onClick={onDelete}>{t('common.confirm')}</Button>
  </div> : <Button variant="outline" disabled={disabled} onClick={() => setConfirm(true)}>{t('common.clear')}</Button>
}
function CollectionItems({ request, username, collection, readOnly, offlineEnabled }: { request: ProfileRequest; username: string; collection: Collection; readOnly: boolean;offlineEnabled:boolean }) {
  const t = useUiTranslation()
  const data = useTravelResources((signal, after) => readCollectionItems(request, username, collection.id, signal, after),!readOnly&&offlineEnabled?travelOfflinePrefix(username)+'items:'+collection.id:undefined, 'resources', readOnly ? undefined : { username, key: 'collection-items:' + collection.id })
  const mutation = useTravelMutation(data.reload)
  const [stored, setStored, storedError] = useTravelDraft<CollectionItem>('item:'+username+':'+collection.id,!readOnly)
  const [initial] = useState(() => ({ ...emptyReference, id: crypto.randomUUID() } as CollectionItem))
  const draft=stored??initial
  const setDraft=(next:CollectionItem)=>setStored(next)
  const path = ownCollectionPath(collection.id) + '/items/'
  return <div className="grid gap-3">
    {!readOnly && <form className="grid gap-3 rounded-ui-xl border border-solid border-border-subtle bg-card p-5" onSubmit={e => {
      e.preventDefault()
      void mutation.run(signal => writeTravelResource(request, path + draft.id, draft, signal),
        () => setDraft({ ...emptyReference, id: crypto.randomUUID() }))
    }}>
      <Choices request={request} value={draft} disabled={mutation.busy} onChange={v => setDraft({
        id: draft.id, placeId: v.placeId !== draft.placeId ? v.placeId : v.postId ? null : v.placeId,
        postId: v.postId !== draft.postId ? v.postId : v.placeId ? null : v.postId,
      })}/>
      <Button type="submit" disabled={mutation.busy || (!draft.placeId && draft.postId === null)}><Plus/>{t('common.save')}</Button>
    </form>}
    {(mutation.error||storedError) && <p role="alert">{t('profile.tripWriteFailed')}</p>}
    {data.items.map(item => <article key={item.id} className="flex flex-wrap items-center justify-between gap-2 rounded-ui-md border border-border p-3">
      <ReferenceLinks item={item}/>{!readOnly && <DeleteAction disabled={mutation.busy} onDelete={() => void mutation.run(signal => writeTravelResource(request, path + item.id, null, signal))}/>}
    </article>)}
    <PageState data={data}/>
  </div>
}
export function TravelCollections({ request, username, readOnly = false }: { request: ProfileRequest; username: string; readOnly?: boolean }) {
  const t = useUiTranslation()
  const [offlineEnabled,setOfflineEnabled]=useState(()=>{try{return !readOnly&&localStorage.getItem(travelOfflinePrefix(username)+'enabled')==='1'}catch{return false}})
  const data = useTravelResources((signal, after) => readCollections(request, username, signal, after),!readOnly&&offlineEnabled?travelOfflinePrefix(username)+'collections':undefined, 'resources', readOnly ? undefined : { username, key: 'collections' })
  const mutation = useTravelMutation(data.reload)
  const [draft, setDraft, draftError] = useTravelDraft<Collection>('collection:'+username, !readOnly)
  const [selected, setSelected] = useState<string | null>(null)
  const collection = data.items.find(v => v.id === selected)
  return <section className="grid min-w-0 gap-4">
    <header className="flex flex-wrap items-center justify-between gap-2">
      <h2 className="m-0 flex items-center gap-2 text-ui-display! font-bold"><Bookmark className="text-primary"/>{t('profile.travelCollections')}</h2>
      {!readOnly && <Button size="lg" disabled={mutation.busy || !!draft} onClick={() => setDraft({ id: crypto.randomUUID(), title: '', shared: false })}><Plus/>{t('profile.travelCreateCollection')}</Button>}
    </header>
    {!readOnly&&<label className="flex items-center gap-2 text-ui-caption"><input type="checkbox" checked={offlineEnabled} onChange={e=>{const enabled=e.target.checked;try{if(enabled)localStorage.setItem(travelOfflinePrefix(username)+'enabled','1');else clearTravelOffline(username);setOfflineEnabled(enabled);data.reload()}catch{/* storage unavailable */}}}/>{t('profile.travelOffline')}</label>}
    {draftError&&<p role="alert">{t('profile.travelSaveError')}</p>}
    {!readOnly && draft && <form className="grid gap-3 rounded-ui-xl border border-solid border-border-subtle bg-card p-4" onSubmit={e => {
      e.preventDefault()
      void mutation.run(signal => writeTravelResource(request, ownCollectionPath(draft.id), { ...draft, title: draft.title.trim() }, signal), () => setDraft(null))
    }}>
      <label className={field}>{t('profile.travelTitle')}<input className={input} maxLength={120} required value={draft.title} disabled={mutation.busy} onChange={e => setDraft({ ...draft, title: e.target.value })}/></label>
      <label className="flex items-center gap-2"><input type="checkbox" checked={draft.shared} disabled={mutation.busy} onChange={e => setDraft({ ...draft, shared: e.target.checked })}/>{t('profile.travelShareCollection')}</label>
      <div className="flex flex-wrap justify-end gap-2"><Button variant="outline" type="button" disabled={mutation.busy} onClick={() => setDraft(null)}>{t('common.cancel')}</Button><Button type="submit" disabled={mutation.busy || !draft.title.trim()}>{t('common.save')}</Button></div>
    </form>}
    {mutation.error && <p role="alert">{t('profile.tripWriteFailed')}</p>}
    <div className="grid min-w-0 items-start gap-4 @min-[680px]:grid-cols-2 @min-[1080px]:grid-cols-3">
    {data.items.filter(item => !readOnly || item.shared).map(item => <article key={item.id} className={'grid min-w-0 gap-4 rounded-ui-xl border border-solid border-border-subtle bg-card p-4 '+(selected===item.id?'col-span-full':'')}>
      <div aria-hidden="true" className="relative isolate grid h-28 place-items-center overflow-hidden rounded-ui-lg bg-linear-to-br from-accent via-muted to-primary/20">
        <div className="absolute h-16 w-24 -rotate-12 rounded-ui-md border-4 border-solid border-card bg-primary/25 shadow-ui-sm"/>
        <div className="relative grid h-16 w-24 rotate-6 place-items-center rounded-ui-md border-4 border-solid border-card bg-accent text-primary shadow-ui-sm"><Bookmark size={28}/></div>
      </div>
      <div className="flex flex-wrap items-center justify-between gap-2"><strong className="wrap-anywhere">{item.title}</strong><span className="text-ui-caption text-muted-foreground">{t(item.shared ? 'profile.travelSharedCollection' : 'profile.passportPrivate')}</span></div>
      <div className="flex flex-wrap gap-2">
        <Button variant="secondary" aria-expanded={selected === item.id} onClick={() => setSelected(selected === item.id ? null : item.id)}>{t('profile.previewDetails')}</Button>
        {!readOnly && <><Button variant="outline" disabled={mutation.busy || !!draft} onClick={() => setDraft(item)}>{t('common.edit')}</Button>
        <DeleteAction disabled={mutation.busy} onDelete={() => void mutation.run(signal => writeTravelResource(request, ownCollectionPath(item.id), null, signal), () => { if (selected === item.id) setSelected(null) })}/></>}
      </div>
      {collection?.id === item.id && <CollectionItems key={item.id} request={request} username={username} collection={item} readOnly={readOnly} offlineEnabled={offlineEnabled}/>}
    </article>)}
    </div>
    <PageState data={data}/>
  </section>
}
export function TripStages({ request, trip, username, upload, initialDay }: { request: ProfileRequest; trip: TravelTrip; username:string; upload?:(files:File[])=>Promise<MediaAttachment[]>; initialDay?:string }) {
  const t = useUiTranslation(), locale = useUiLocale()
  const [selectedDay, setSelectedDay] = useState(initialDay ?? '')
  const path = stagePath(trip.id)
  const data = useTravelResources((signal, after) => readStages(request, trip.id, signal, after), undefined, 'resources', { username, key: 'trip-stages:' + trip.id })
  const mutation = useTravelMutation(data.reload)
  const tripDayCount = Math.floor((Date.parse(trip.endDate) - Date.parse(trip.startDate)) / 86400000) + 1
  const calendarDays = Number.isFinite(tripDayCount) && tripDayCount > 0 && tripDayCount <= 366 ? Array.from({length: tripDayCount}, (_,index)=>new Date(Date.parse(trip.startDate)+index*86400000).toISOString().slice(0,10)) : [trip.startDate]
  const days = [...new Set([...calendarDays, ...(initialDay ? [initialDay] : []), ...data.items.map(item => item.day)])].sort()
  const effectiveDay = days.includes(selectedDay) ? selectedDay : ''
  const dayLabel = (day: string) => formatUiDate(day, locale, { dateStyle: 'medium', timeZone: 'UTC' })
  const dayNumber = (day: string) => Math.round((Date.parse(day) - Date.parse(trip.startDate)) / 86400000) + 1
  const visibleDays = effectiveDay ? [effectiveDay] : days
  const [draft, setDraft, draftError] = useTravelDraft<TripStage>('stage:'+username+':'+trip.id)
  const [uploadBusy,setUploadBusy]=useState(false)
  const [uploadError,setUploadError]=useState(false)
  return <section className="grid gap-3">
    <header className="flex flex-wrap items-center justify-between gap-2">
      <h3 className="flex items-center gap-2 text-ui-section font-bold"><Route/>{t('profile.previewItinerary')}</h3>
      <Button disabled={mutation.busy || !!draft} onClick={() => setDraft({ ...emptyReference, id: crypto.randomUUID(), day: effectiveDay || trip.startDate, note: '' })}><Plus/>{t('profile.travelAddStage')}</Button>
    </header>
    <p className="m-0 text-ui-caption text-muted-foreground">{t('profile.travelStagePrivacy')}</p>
    <nav aria-label={t('profile.previewItinerary')} className="flex min-w-0 gap-2 overflow-x-auto pb-2 snap-x">
      <Button size="sm" variant={effectiveDay ? 'outline' : 'secondary'} aria-pressed={!effectiveDay} className="shrink-0" onClick={() => setSelectedDay('')}>{t('profile.travelFilterAll')}</Button>
      {days.map(day => <Button key={day} size="sm" variant={effectiveDay === day ? 'secondary' : 'outline'} aria-pressed={effectiveDay === day} className="h-auto shrink-0 snap-start flex-col items-start gap-1 py-2" onClick={() => setSelectedDay(day)}>
        <span>{t('profile.previewDay')} {formatUiNumber(dayNumber(day), locale)}</span><span className="text-ui-caption text-muted-foreground">{dayLabel(day)}</span>
      </Button>)}
    </nav>
    {draft && <form className="grid gap-2 rounded-ui-md border border-border p-3" onSubmit={e => {
      e.preventDefault()
      const { id, day, note, placeId, postId, photos,version } = draft
      void mutation.run(signal => writeTravelResource(request, path + '/' + id, { id, day, note, placeId, postId, photos:photos?.map(attachmentRequestBody)??[],version:version??0 }, signal), () => setDraft(null))
    }}>
      <label className={field}>{t('profile.previewDay')}<input type="date" required className={input} min={trip.startDate} max={trip.endDate} value={draft.day} disabled={mutation.busy||uploadBusy} onChange={e => setDraft({ ...draft, day: e.target.value })}/></label>
      <label className={field}>{t('profile.travelNotes')}<textarea className={input} maxLength={2000} value={draft.note} disabled={mutation.busy||uploadBusy} onChange={e => setDraft({ ...draft, note: e.target.value })}/></label>
      <Choices request={request} value={draft} disabled={mutation.busy||uploadBusy} onChange={v => setDraft({ ...draft, ...v })}/>
      {upload && <label className={field}>{t('profile.travelStagePhotos')}<input type="file" accept="image/*" multiple disabled={mutation.busy||uploadBusy||(draft.photos?.length??0)>=4} onChange={e=>{const files=Array.from(e.target.files??[]).slice(0,4-(draft.photos?.length??0));if(!files.length)return;setUploadBusy(true);setUploadError(false);void upload(files).then(photos=>setDraft({...draft,photos:[...(draft.photos??[]),...photos.filter(a=>a.kind==='image')].slice(0,4)})).catch(()=>setUploadError(true)).finally(()=>setUploadBusy(false))}}/></label>}
      {draft.photos?.map((photo,i)=><div key={photo.storageRef} className="flex items-center gap-2"><span className="min-w-0 wrap-anywhere">{photo.name}</span><Button type="button" variant="outline" disabled={uploadBusy||mutation.busy} onClick={()=>setDraft({...draft,photos:draft.photos?.filter((_,j)=>j!==i)})}>{t('common.clear')}</Button></div>)}
      {uploadError&&<p role="alert">{t('profile.tripWriteFailed')}</p>}
      {draftError&&<p role="alert">{t('profile.travelSaveError')}</p>}
      <div className="flex flex-wrap justify-end gap-2"><Button type="button" variant="outline" disabled={mutation.busy||uploadBusy} onClick={() => setDraft(null)}>{t('common.cancel')}</Button><Button type="submit" disabled={mutation.busy || uploadBusy || !(draft.note.trim() || draft.placeId || draft.postId || draft.photos?.length)}>{t('common.save')}</Button></div>
    </form>}
    {mutation.error && <p role="alert">{t('profile.tripWriteFailed')}</p>}
    {visibleDays.map(day => {
      const stages = data.items.filter(item => item.day === day).sort((a, b) => a.id.localeCompare(b.id))
      if (!stages.length && !effectiveDay) return null
      return <section key={day} className="grid min-w-0 gap-3">
        <h4 className="m-0 flex flex-wrap items-center gap-2 text-ui-label font-semibold"><CalendarDays size={18} className="text-primary"/>{t('profile.previewDay')} {formatUiNumber(dayNumber(day), locale)} <span className="text-muted-foreground">· {dayLabel(day)}</span></h4>
        {stages.length === 0 && !data.loading && !data.error && data.items.length > 0 && <p className="m-0 text-ui-caption text-muted-foreground">{t('profile.travelNoResults')}</p>}
        <ol className="m-0 grid min-w-0 list-none gap-0 p-0">
          {stages.map((item, index) => <li key={item.id} className="relative grid min-w-0 grid-cols-[2rem_minmax(0,1fr)] gap-2">
            <div className="relative flex justify-center">
              {index < stages.length - 1 && <span aria-hidden="true" className="absolute top-8 bottom-0 border-s border-dashed border-primary/40"/>}
              <span aria-hidden="true" className="relative grid size-8 place-items-center rounded-full bg-accent text-primary"><MapPin size={16}/></span>
            </div>
            <article className="mb-3 grid min-w-0 gap-3 rounded-ui-md border border-border-subtle bg-background p-3">
              {item.note && <p className="m-0 whitespace-pre-wrap wrap-anywhere text-ui-body">{item.note}</p>}
              <ReferenceLinks item={item}/>
              {!!item.photos?.some(photo => photo.url) && <div className="grid grid-cols-2 gap-2 sm:grid-cols-3">{item.photos.map(photo => photo.url && <img key={photo.storageRef} src={photo.url} alt={photo.name} loading="lazy" decoding="async" className="aspect-[4/3] w-full rounded-ui-md object-cover"/>)}</div>}
              <div className="flex flex-wrap gap-2"><Button variant="outline" size="sm" disabled={mutation.busy || !!draft} onClick={() => setDraft(item)}>{t('common.edit')}</Button><DeleteAction disabled={mutation.busy} onDelete={() => void mutation.run(signal => writeTravelResource(request, path + '/' + item.id, null, signal))}/></div>
            </article>
          </li>)}
        </ol>
      </section>
    })}
    <PageState data={data}/>
  </section>
}