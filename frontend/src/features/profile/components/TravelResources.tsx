import { useState } from 'react'
import { Link } from 'react-router-dom'
import { FileText, CalendarDays, MapPin, Plus, Route } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { JourneyCardsSkeleton, JourneyLoading } from './JourneyLoading'
import { placeUrl } from '@/shared/api/places'
import { feedPostPath } from '@/shared/utils/feedPostPath'
import { formatUiDate, formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { SearchField } from '@/shared/ui/search-field'
import { readChoices, useChoiceSearch, type ChoiceKind } from '../hooks/useCollectionChoices'
import type { ProfileRequest } from '../api/profile'
import type { TravelTrip } from '../api/travelPassport'
import { stagePath, readStages, writeTravelResource, type CollectionItem, type TripStage, type TravelReference } from '../api/travelResources'
import { attachmentRequestBody, type MediaAttachment } from '@/shared/utils/media'
import { useTravelDraft } from '../hooks/useTravelDraft'
import { TravelPhotoGrid } from './TravelMediaViewer'
import { useTravelResources, useTravelMutation } from '../hooks/useTravelResources'

const field = 'grid min-w-0 gap-1 text-ui-label font-medium'
const input = 'min-h-control-touch w-full min-w-0 rounded-ui-md border border-border bg-card px-3 py-2 text-foreground'
const emptyReference = { placeId: null, postId: null }
export function SavedPostsEmpty() {
  const t = useUiTranslation()
  return <p className="m-0 text-ui-label text-muted-foreground" role="status">
    {t('profile.travelNoSavedPosts')}{' '}
    <Link className="font-medium text-primary underline" to="/feed?feed=saved">{t('profile.travelSavedPosts')}</Link>
  </p>
}

type ReferenceFieldProps = { request: ProfileRequest; kind: ChoiceKind; selected: string; onSelect: (id: string) => void; disabled: boolean }
function ReferenceOptions({ request, kind, selected, onSelect, disabled, query, waiting }: ReferenceFieldProps & { query: string; waiting: boolean }) {
  const t = useUiTranslation()
  const isPost = kind === 'post'
  const data = useTravelResources((signal, before) => readChoices(request, kind, query, signal, before))
  const items = waiting ? [] : data.items.map(item => ({
    id: item.placeId ?? String(item.postId),
    label: [item.title || t('profile.travelOpenPost'), item.subtitle].filter(Boolean).join(' · '),
  }))
  const empty = !waiting && !data.loading && !data.error && items.length === 0
  return <>
    <label className={field}>{t(isPost ? 'profile.travelSavedPosts' : 'profile.travelPlaces')}
      <select className={input} disabled={disabled || waiting || items.length === 0 && !selected} value={selected} onChange={e => onSelect(e.target.value)}>
        <option value="">{t(isPost ? 'profile.travelSelectPost' : 'profile.travelSelectPlace')}</option>
        {selected && !items.some(item => item.id === selected) && <option value={selected}>{selected}</option>}
        {items.map(item => <option key={item.id} value={item.id}>{item.label || item.id}</option>)}
      </select>
    </label>
    {(waiting || data.loading) && <p role="status" className="text-ui-caption text-muted-foreground">{t('common.loading')}</p>}
    {!waiting && data.error && <div className="flex flex-wrap items-center gap-2" role="alert">
      <span>{t('profile.travelUnavailable')}</span>
      <Button type="button" variant="outline" disabled={disabled} onClick={data.cursor ? data.more : data.reload}>{t('common.retry')}</Button>
    </div>}
    {empty && (isPost && !query ? <SavedPostsEmpty /> :
      <p className="text-ui-caption text-muted-foreground" role="status">{t('profile.travelNoResults')}</p>)}
    {!waiting && data.cursor && !data.error && <Button type="button" className="w-fit" variant="outline" disabled={disabled || data.loading} onClick={() => void data.more()}>{t('profile.loadOlderPosts')}</Button>}
  </>
}

function ReferenceField(props: ReferenceFieldProps) {
  const t = useUiTranslation()
  const [query, setQuery] = useState('')
  const { query: settled, waiting } = useChoiceSearch(query)
  const label = t(props.kind === 'post' ? 'profile.travelSearchSavedPost' : 'profile.travelSearchPlace')
  return <div className="grid min-w-0 gap-1">
    <SearchField aria-label={label} placeholder={label} value={query} maxLength={props.kind === 'post' ? 120 : 100}
      disabled={props.disabled} onValueChange={setQuery} onKeyDown={event => {
        if (event.key === 'Enter' && !event.nativeEvent.isComposing) event.preventDefault()
      }} />
    <ReferenceOptions key={settled} {...props} query={settled} waiting={waiting} />
  </div>
}

export function Choices({ request, value, onChange, disabled, placesOnly = false }: { request: ProfileRequest; value: TravelReference; onChange: (v: TravelReference) => void; disabled: boolean; placesOnly?: boolean }) {
  return <div className="grid gap-3">
    <ReferenceField request={request} kind="place" selected={value.placeId ?? ''} disabled={disabled} onSelect={id => onChange({ ...value, placeId: id || null })} />
    {!placesOnly && <ReferenceField request={request} kind="post" selected={value.postId == null ? '' : String(value.postId)} disabled={disabled} onSelect={id => onChange({ ...value, postId: id ? Number(id) : null })} />}
  </div>
}
export function ReferenceLinks({ item }: { item: CollectionItem }) {
  const t = useUiTranslation()
  return <div className="flex flex-wrap gap-2 text-ui-label">
    {item.placeId && <Link className="flex items-center gap-2 rounded-ui-md bg-muted p-3 font-medium text-primary" to={placeUrl(item.placeId)}><MapPin size={20}/>{item.placeName || item.placeId}</Link>}
    {item.postId != null && <Link className="flex items-center gap-2 rounded-ui-md bg-muted p-3 font-medium text-primary" to={feedPostPath(item.postId)}><FileText size={20}/>{t('profile.travelOpenPost')} · {item.postId}</Link>}
  </div>
}
export function PageState({ data }: { data: ReturnType<typeof useTravelResources> }) {
  const t = useUiTranslation()
  return <>
    {data.loading && (data.items.length === 0 ? <JourneyLoading><JourneyCardsSkeleton kind="rows" count={2}/></JourneyLoading> : <p role="status">{t('common.loading')}</p>)}
    {data.offline && <p role="status">{t('profile.travelOffline')}</p>}
    {data.error && <div role="alert"><p>{t('profile.travelUnavailable')}</p><Button variant="outline" onClick={data.cursor ? data.more : data.reload}>{t('common.retry')}</Button></div>}
    {!data.loading && !data.error && data.items.length === 0 && <p className="text-muted-foreground">{t('profile.travelNoResults')}</p>}
    {data.cursor && !data.error && <Button variant="outline" disabled={data.loading} onClick={() => void data.more()}>{t('profile.boardMore')}</Button>}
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
              <TravelPhotoGrid modal photos={item.photos ?? []} location={item.placeName} date={item.day} className="grid grid-cols-2 gap-2 sm:grid-cols-3" imageClassName="aspect-[4/3] w-full rounded-ui-md" />
              <div className="flex flex-wrap gap-2"><Button variant="outline" size="sm" disabled={mutation.busy || !!draft} onClick={() => setDraft(item)}>{t('common.edit')}</Button><DeleteAction disabled={mutation.busy} onDelete={() => void mutation.run(signal => writeTravelResource(request, path + '/' + item.id, null, signal))}/></div>
            </article>
          </li>)}
        </ol>
      </section>
    })}
    <PageState data={data}/>
  </section>
}
