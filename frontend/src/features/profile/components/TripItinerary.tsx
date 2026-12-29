import { useEffect, useState, type FormEvent } from 'react'
import { Pencil, Plus, Route, X } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogDescription, DialogTitle } from '@/shared/ui/dialog'
import { Input } from '@/shared/ui/input'
import { formatUiDate, formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { attachmentRequestBody } from '@/shared/utils/media'
import type { ProfileRequest } from '../api/profile'
import type { TravelTrip } from '../api/travelPassport'
import { readStages, stagePath, writeTravelResource, type TripStage } from '../api/travelResources'
import { useTravelDraft } from '../hooks/useTravelDraft'
import { useTravelMutation, useTravelResources } from '../hooks/useTravelResources'
import { todoCode } from '../utils/placeSuggestions'
import { PageState, ReferenceLinks } from './TravelResources'
import { TravelPhotoGrid } from './TravelMediaViewer'

const label = 'grid min-w-0 gap-1.5 text-ui-label font-semibold'
const hours = ['09:00', '14:00', '18:00']

export function TripStages({ request, trip, username, initialDay, onCount }: { request: ProfileRequest; trip: TravelTrip; username: string; initialDay?: string; onCount?: (count: number) => void }) {
  const t = useUiTranslation(), locale = useUiLocale()
  const [selectedDay, setSelectedDay] = useState(initialDay ?? '')
  const [removing, setRemoving] = useState('')
  const [today] = useState(() => new Date().toLocaleDateString('sv'))
  const path = stagePath(trip.id)
  const data = useTravelResources((signal, after) => readStages(request, trip.id, signal, after), undefined, 'resources', { username, key: 'trip-stages:' + trip.id })
  const mutation = useTravelMutation(data.reload)
  useEffect(() => onCount?.(data.items.length), [data.items.length, onCount])
  const [draft, setDraft, draftError] = useTravelDraft<TripStage>('stage:' + username + ':' + trip.id)
  const length = Math.floor((Date.parse(trip.endDate) - Date.parse(trip.startDate)) / 86400000) + 1
  const calendar = length > 0 && length <= 366 ? Array.from({ length }, (_, index) => new Date(Date.parse(trip.startDate) + index * 86400000).toISOString().slice(0, 10)) : [trip.startDate.slice(0, 10)]
  const days = [...new Set([...calendar, ...data.items.map(item => item.day)])].sort()
  const day = [selectedDay.slice(0, 10), today].find(value => days.includes(value)) ?? days[0]
  const dayNumber = (value: string) => formatUiNumber(Math.round((Date.parse(value) - Date.parse(trip.startDate)) / 86400000) + 1, locale)
  const onDay = (value: string) => data.items.filter(item => item.day === value).sort((a, b) => (a.startsAt || '99').localeCompare(b.startsAt || '99') || a.id.localeCompare(b.id))
  const code = todoCode(trip.destination)
  const add = () => setDraft({ id: crypto.randomUUID(), day, startsAt: '09:00', name: '', note: '', placeId: null, postId: null })
  const suggest = () => void mutation.run(async signal => {
    const list = t(`profile.tripTodo${code!}`).split('|'), perDay = Math.ceil(list.length / calendar.length)
    try {
      for (const [index, name] of list.entries()) {
        const id = crypto.randomUUID()
        await writeTravelResource(request, path + '/' + id, { id, day: calendar[Math.floor(index / perDay)], startsAt: hours[index % perDay % hours.length], name, note: '', placeId: null, postId: null, photos: [], version: 0 }, signal)
      }
    } catch (error) { data.reload(); throw error }
  })
  const save = (event: FormEvent) => {
    event.preventDefault()
    if (!draft?.name?.trim()) return
    const { id, day: on, startsAt, name, note, placeId, postId, photos, version } = draft
    void mutation.run(signal => writeTravelResource(request, path + '/' + id, { id, day: on, startsAt: startsAt || null, name: name!.trim(), note, placeId, postId, photos: photos?.map(attachmentRequestBody) ?? [], version: version ?? 0 }, signal), () => setDraft(null))
  }
  const addButton = <Button variant="ghost" className="w-fit text-primary" disabled={mutation.busy || Boolean(draft)} onClick={add}><Plus />{t('profile.tripAddStop')}</Button>
  return <section className="grid min-w-0 gap-3">
    <h3 className="m-0 flex items-center gap-2 text-ui-section font-bold"><Route />{t('profile.previewItinerary')}</h3>
    {code && !data.items.length && !data.loading && !data.error && <div className="flex flex-wrap items-center justify-between gap-3 rounded-ui-lg bg-accent p-3.5">
      <div className="grid min-w-0 gap-1">
        <b>{t('profile.tripSuggestTitle')}</b>
        <span className="text-ui-label text-muted-foreground">{t('profile.tripSuggestHint', { place: trip.destination.split(',')[0] })}</span>
      </div>
      <Button disabled={mutation.busy} onClick={suggest}><Route />{t('profile.tripSuggest')}</Button>
    </div>}
    {days.length > 1 && <nav aria-label={t('profile.previewItinerary')} className="flex min-w-0 gap-2 overflow-x-auto pb-1">
      {days.map(value => <Button key={value} variant={day === value ? 'secondary' : 'outline'} aria-pressed={day === value} className="h-auto min-h-14 shrink-0 flex-col items-start gap-0.5 px-4 py-2" onClick={() => setSelectedDay(value)}>
        <b>{t('profile.previewDay')} {dayNumber(value)}</b>
        <span className="text-ui-caption text-muted-foreground">{formatUiDate(value, locale, { day: 'numeric', month: 'numeric', timeZone: 'UTC' })} · {formatUiNumber(onDay(value).length, locale)}</span>
      </Button>)}
    </nav>}
    {mutation.error && !draft && <p role="alert">{t('profile.tripWriteFailed')}</p>}
    <ol className="m-0 grid min-w-0 list-none p-0">
      {onDay(day).map(item => <li key={item.id}>
        <article className="grid min-w-0 grid-cols-[3rem_minmax(0,1fr)_auto] gap-2">
          <time className="text-ui-label font-semibold">{item.startsAt || '—'}</time>
          <div className="grid min-w-0 gap-1 border-s-2 border-primary/20 pb-4 ps-4">
            {(item.name || item.placeName) && <b className="wrap-anywhere">{item.name || item.placeName}</b>}
            {item.note && <p className="m-0 whitespace-pre-wrap wrap-anywhere text-ui-label text-muted-foreground">{item.note}</p>}
            <ReferenceLinks item={item} />
            <TravelPhotoGrid modal photos={item.photos ?? []} location={item.placeName} date={item.day} className="grid grid-cols-2 gap-2 sm:grid-cols-3" imageClassName="aspect-[4/3] w-full rounded-ui-md" />
          </div>
          {removing === item.id ? <span className="flex flex-col gap-2">
            <Button variant="destructive" size="sm" disabled={mutation.busy} onClick={() => void mutation.run(signal => writeTravelResource(request, path + '/' + item.id, null, signal), () => setRemoving(''))}>{t('common.confirm')}</Button>
            <Button variant="outline" size="sm" disabled={mutation.busy} onClick={() => setRemoving('')}>{t('common.cancel')}</Button>
          </span> : <span className="flex items-start">
            <Button variant="ghost" size="icon" aria-label={t('profile.tripEditStop')} disabled={mutation.busy} onClick={() => setDraft({ ...item, name: item.name || item.placeName || '' })}><Pencil size={16} /></Button>
            <Button variant="ghost" size="icon" aria-label={t('profile.tripRemoveStop')} disabled={mutation.busy} onClick={() => setRemoving(item.id)}><X size={16} /></Button>
          </span>}
        </article>
      </li>)}
    </ol>
    {!onDay(day).length && !data.loading && !data.error ? <div className="grid justify-items-center gap-2 rounded-ui-lg border border-dashed border-border p-5 text-center">
      <p className="m-0 text-ui-label text-muted-foreground">{t('profile.tripDayEmpty')}</p>
      {addButton}
    </div> : addButton}
    {(data.loading || data.error || data.cursor) && <PageState data={data} />}
    <Dialog open={Boolean(draft)} onOpenChange={open => { if (!open && !mutation.busy) setDraft(null) }}>
      {draft && <DialogContent className="max-w-110 rounded-ui-xl">
        <DialogTitle>{draft.version === undefined ? t('profile.tripStopDay', { day: dayNumber(draft.day) }) : t('profile.tripEditStop')}</DialogTitle>
        <DialogDescription className="sr-only">{trip.title}</DialogDescription>
        <form className="grid min-w-0 gap-3.5" onSubmit={save}>
          <label className={label}>{t('profile.tripStopTime')}<Input type="time" className="h-control-touch" value={draft.startsAt ?? ''} disabled={mutation.busy} onChange={event => setDraft({ ...draft, startsAt: event.target.value })} /></label>
          <label className={label}>{t('profile.tripStopName')}<Input className="h-control-touch" required maxLength={160} value={draft.name ?? ''} disabled={mutation.busy} onChange={event => setDraft({ ...draft, name: event.target.value })} /></label>
          <label className={label}>{t('profile.tripStopNote')}<Input className="h-control-touch" maxLength={2000} value={draft.note} disabled={mutation.busy} onChange={event => setDraft({ ...draft, note: event.target.value })} /></label>
          {(mutation.error || draftError) && <p role="alert">{t('profile.tripWriteFailed')}</p>}
          <Button type="submit" size="lg" className="w-full" disabled={mutation.busy}>{draft.version === undefined ? t('profile.tripAdd') : t('common.save')}</Button>
        </form>
      </DialogContent>}
    </Dialog>
  </section>
}
