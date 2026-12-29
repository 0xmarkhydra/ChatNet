import { useState } from 'react'
import { Link } from 'react-router-dom'
import { FileText, MapPin } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { JourneyCardsSkeleton, JourneyLoading } from './JourneyLoading'
import { placeUrl } from '@/shared/api/places'
import { feedPostPath } from '@/shared/utils/feedPostPath'
import { useUiTranslation } from '@/shared/i18n/locale'
import { SearchField } from '@/shared/ui/search-field'
import { readChoices, useChoiceSearch, type ChoiceKind } from '../hooks/useCollectionChoices'
import type { ProfileRequest } from '../api/profile'
import { type CollectionItem, type TravelReference } from '../api/travelResources'
import { useTravelResources } from '../hooks/useTravelResources'

const field = 'grid min-w-0 gap-1 text-ui-label font-medium'
const input = 'min-h-control-touch w-full min-w-0 rounded-ui-md border border-border bg-card px-3 py-2 text-foreground'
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
