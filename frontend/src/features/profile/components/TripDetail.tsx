import { useState } from 'react'
import { Link } from 'react-router-dom'
import { ArrowLeft, CalendarDays, MapPin, Pencil } from 'lucide-react'
import { placeUrl } from '@/shared/api/places'
import { Button } from '@/shared/ui/button'
import { formatUiDate, formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import type { ProfileRequest } from '../api/profile'
import type { TravelTrip } from '../api/travelPassport'
import { readMembers, readPacking } from '../api/travelResources'
import { useTravelResources } from '../hooks/useTravelResources'
import { placeSeason, todoCode } from '../utils/placeSuggestions'
import { tripDays } from '../utils/travelYear'
import TravelCover from './TravelCover'
import { TravelPhotoOpener, type TravelMedia } from './TravelMediaViewer'
import { TripBox, TripCosts, TripPacking } from './TripBoxes'
import { TripStages } from './TripItinerary'
import { TripMembers, TripRecaps } from './TravelJournalExtras'

type Props = {
  request: ProfileRequest
  trip: TravelTrip
  username: string
  today: string
  initialDay?: string
  photos: TravelMedia[]
  cover?: string
  canWrite: boolean
  onBack: () => void
  onEdit: () => void
}

export default function TripDetail({ request, trip, username, today, initialDay, photos, cover, canWrite, onBack, onEdit }: Props) {
  const t = useUiTranslation(), locale = useUiLocale()
  const [stops, setStops] = useState(0)
  const packing = useTravelResources(signal => readPacking(request, trip.id, signal), undefined, 'resources', { username, key: 'trip-packing:' + trip.id })
  const members = useTravelResources(async signal => ({ items: (await readMembers(request, trip.id, signal)).map(member => ({ ...member, id: member.username })), nextCursor: null }), undefined, 'resources', { username, key: 'trip-members:' + trip.id })
  const start = trip.startDate.slice(0, 10), end = trip.endDate.slice(0, 10)
  const past = end < today
  const left = Math.round((Date.parse(start) - Date.parse(today)) / 86_400_000)
  const days = tripDays(trip.startDate, trip.endDate)
  const code = todoCode(trip.destination)
  const inSeason = code ? placeSeason(code, Number(start.slice(5, 7))).wait === 0 : null
  const packed = packing.items.filter(item => item.packed).length
  const date = (day: string) => formatUiDate(day, locale, { dateStyle: 'medium', timeZone: 'UTC' })
  const status = past ? t('profile.travelFinished') : left > 0 ? t('profile.dashDaysLeft', { count: left }) : t('profile.travelOngoingTrip')
  const stats = [
    [t(left > 0 ? 'profile.tripDaysToGo' : 'profile.tripDayOfTrip'), formatUiNumber(left > 0 ? left : 1 - left, locale)],
    [t('profile.tripLength'), t('profile.tripDays', { count: days })],
    [t('profile.tripStopCount'), formatUiNumber(stops, locale)],
    [t('profile.tripPacked'), packed + '/' + packing.items.length],
  ]
  const edit = <Button variant="outline" disabled={!canWrite} onClick={onEdit}><Pencil size={16} />{t('common.edit')}</Button>
  const memories = (past || photos.length > 0) && <TripBox title={t('profile.tripMemories')}>
    {photos.length ? <ul className="m-0 grid list-none grid-cols-3 gap-2.5 p-0">
      {photos.map((photo, index) => <li key={photo.storageRef} className="relative aspect-square overflow-hidden rounded-ui-lg">
        <img src={photo.url} alt={photo.location ?? trip.destination} loading="lazy" className="size-full object-cover" />
        <span className="absolute top-1 end-1"><TravelPhotoOpener items={photos} initialIndex={index} /></span>
      </li>)}
    </ul> : <p className="m-0 text-ui-label text-muted-foreground">{t('profile.tripNoMemories')}</p>}
  </TripBox>
  const plan = <div className="min-w-0 rounded-ui-xl border border-border-subtle bg-card p-4 sm:p-5">
    <TripStages key={trip.id + ':' + (initialDay ?? '')} initialDay={initialDay} request={request} trip={trip} username={username} onCount={setStops} />
  </div>
  return <section className="@container grid min-w-0 gap-4">
    <div className="flex items-center justify-between gap-3">
      <Button variant="ghost" className="w-fit" onClick={onBack}><ArrowLeft size={18} />{t('profile.travelTrips')}</Button>
      {edit}
    </div>
    <div className="relative h-[clamp(200px,19vw,260px)] overflow-hidden rounded-ui-xl border border-border-subtle bg-card">
      <TravelCover src={cover} destination={trip.destination} className="absolute inset-0 size-full" />
      <div aria-hidden="true" className="pointer-events-none absolute inset-0 bg-linear-to-t from-black/70 to-transparent" />
      <div className="absolute start-4 top-4 flex flex-wrap gap-2 text-ui-label font-semibold">
        <span className="rounded-full bg-card px-3 py-1 text-primary">{status}</span>
        {!past && inSeason !== null && <span className="rounded-full bg-card px-3 py-1 text-foreground">{t(inSeason ? 'profile.tripInSeason' : 'profile.tripOffSeason')}</span>}
      </div>
      <div className="absolute inset-x-4 bottom-4 grid gap-1 text-white">
        <h2 className="m-0 wrap-anywhere text-ui-display! font-bold text-white">{trip.title}</h2>
        <div className="flex flex-wrap gap-x-4 gap-y-1 text-ui-label font-semibold">
          <span className="flex items-center gap-1.5"><CalendarDays size={16} />{date(start)} - {date(end)}</span>
          <span className="flex items-center gap-1.5"><MapPin size={16} />{trip.destination}</span>
        </div>
      </div>
    </div>
    {!past && <dl className="m-0 grid grid-cols-2 gap-px overflow-hidden rounded-ui-xl border border-border-subtle bg-border-subtle @min-[560px]:grid-cols-4">
      {stats.map(([label, value], index) => <div key={label} className="flex min-w-0 flex-col-reverse items-center gap-0.5 bg-card px-3 py-3 text-center">
        <dt className="text-ui-caption text-muted-foreground">{label}</dt>
        <dd className={index ? 'm-0 text-ui-section font-bold' : 'm-0 text-ui-section font-bold text-primary'}>{value}</dd>
      </div>)}
    </dl>}
    {trip.lookingForCompanion && <p className="m-0 text-ui-label text-primary">{t('profile.travelCompanion')}</p>}
    {past && memories}
    {plan}
    {!past && memories}
    <div className="grid min-w-0 gap-4 @min-[560px]:grid-cols-2 @journey-wide:grid-cols-3">
      {!past && <TripPacking request={request} trip={trip} data={packing} />}
      <TripCosts request={request} trip={trip} username={username} past={past} people={1 + members.items.filter(member => member.accepted).length} />
      <TripBox title={t('profile.tripWith')}>
        <TripMembers request={request} username={username} data={members} trip={trip} />
      </TripBox>
    </div>
    {!!trip.stops?.length && <TripBox title={t('profile.travelPlaces')}>
      <p className="m-0 text-ui-caption text-muted-foreground">{t('discover.privateStops')}</p>
      <div className="flex flex-wrap gap-2">
        {trip.stops.map(stop => <Link key={stop.id} to={placeUrl(stop.id)} className="flex min-h-control-touch items-center gap-2 rounded-ui-md bg-secondary px-3 text-primary no-underline"><MapPin size={16} />{stop.name}</Link>)}
      </div>
    </TripBox>}
    {left <= 0 && <div className="rounded-ui-xl border border-border-subtle bg-card p-4 sm:p-5"><TripRecaps request={request} trip={trip} username={username} /></div>}
  </section>
}
