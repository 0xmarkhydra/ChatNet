import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { CalendarDays, MapPin, Plus, Route } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { placeUrl } from '@/shared/api/places'
import { feedPostPath } from '@/shared/utils/feedPostPath'
import { formatUiDate, formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { useLatest } from '@/shared/hooks/useLatest'
import type { ProfileRequest } from '../api/profile'
import type { TravelTrip } from '../api/travelPassport'
import { stagePath, readStages, readTravelChoices, writeTravelResource, type CollectionItem, type TripStage, type TravelReference } from '../api/travelResources'
import { attachmentRequestBody, type MediaAttachment } from '@/shared/utils/media'
import { useTravelDraft } from '../hooks/useTravelDraft'
import { useTravelResources, useTravelMutation } from '../hooks/useTravelResources'
import { TripPlaceSearch } from './TripPlannerFields'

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
    <div className={field}><span>{t('profile.travelPlaces')}</span>
      <TripPlaceSearch request={request} value={value.placeId} selectedLabel={choices?.places.find(p=>p.id===value.placeId)?.name} disabled={disabled} onSelect={place=>onChange({...value,placeId:place?.id??null})}/>
    </div>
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
    {data.loading && <p role="status">{t('common.loading')}</p>}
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
export function TripStages({ request, trip, username, upload, initialDay }: { request: ProfileRequest; trip: TravelTrip; username:string; upload?:(files:File[])=>Promise<MediaAttachment[]>; initialDay?:string }) {
  const t = useUiTranslation(), locale = useUiLocale()
  const [selectedDay, setSelectedDay] = useState(initialDay ?? '')
  const path = stagePath(trip.id)
  const data = useTravelResources((signal, after) => readStages(request, trip.id, signal, after))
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