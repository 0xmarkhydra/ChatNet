import { ArrowRight, ArrowUpRight, CalendarDays, Plus, UserRound } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { formatUiDate, formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import type { ProfileRequest } from '../api/profile'
import type { TravelTrip } from '../api/travelPassport'
import { readMembers, readStages, type TripStage } from '../api/travelResources'
import { useTravelResources } from '../hooks/useTravelResources'
import TravelCover from './TravelCover'

export function tripStopPreview(stages: TripStage[]) {
  const ordered = [...stages].sort((a, b) => a.day.localeCompare(b.day) || a.id.localeCompare(b.id))
  if (ordered.length <= 4) return ordered
  return [ordered[0], ordered[Math.floor(ordered.length / 3)], ordered[Math.floor(ordered.length * 2 / 3)], ordered[ordered.length - 1]]
}

export default function JourneyTripTicket({ trip, index, request, cover, username, open }: {
  trip: TravelTrip; index: number; request: ProfileRequest; cover?: string; username: string; open: (day?: string) => void
}) {
  const t = useUiTranslation(), locale = useUiLocale()
  const stages = useTravelResources((signal, after) => readStages(request, trip.id, signal, after))
  const members = useTravelResources(async signal => ({ items: (await readMembers(request, trip.id, signal)).map(member => ({ ...member, id: member.username })), nextCursor: null }))
  const stops = tripStopPreview(stages.items)
  const people = [username, ...members.items.filter(member => member.accepted && member.username !== username).map(member => member.username)]
  const days = (Date.parse(trip.endDate) - Date.parse(trip.startDate)) / 86400000 + 1
  const date = (day: string) => formatUiDate(day, locale, { dateStyle: 'medium', timeZone: 'UTC' })
  const number = (value: number) => formatUiNumber(value, locale)
  const accents = ['text-primary', 'text-success', 'text-info'] as const
  const accent = accents[index % accents.length]
  return <article className={`grid min-w-0 overflow-hidden rounded-ui-xl border border-border-subtle bg-card shadow-ui-sm @min-[660px]:min-h-[258px] ${index % 2 ? '@min-[660px]:grid-cols-[minmax(0,1fr)_43%]' : '@min-[660px]:grid-cols-[43%_minmax(0,1fr)]'}`}>
    <button type="button" aria-label={t('profile.previewDetails') + ' ' + trip.title} onClick={() => open()} className={`group relative block min-h-44 w-full overflow-hidden border-0 bg-muted p-0 text-start @min-[660px]:min-h-[258px] ${index % 2 ? '@min-[660px]:order-last' : ''}`}>
      <TravelCover src={cover} destination={trip.destination} className="absolute inset-0 size-full motion-safe:transition-transform motion-safe:duration-300 group-hover:scale-[1.045]" />
      <span className="absolute start-4 top-4 flex max-w-[calc(100%-2rem)] items-center gap-2 rounded-full bg-black/55 px-3 py-2 text-ui-caption font-medium text-white backdrop-blur-sm"><CalendarDays size={16} className="shrink-0"/>{date(trip.startDate)} - {date(trip.endDate)}</span>
    </button>
    <div className={`grid min-w-0 content-between gap-3 p-4 @min-[660px]:px-6 ${accent}`}>
      <div className="grid min-w-0 gap-1">
        <div className="flex items-start justify-between gap-2">
          <button type="button" onClick={() => open()} className="min-w-0 cursor-pointer border-0 bg-transparent p-0 text-start text-foreground hover:text-primary"><h3 className="m-0 wrap-anywhere text-xl font-bold">{trip.title}</h3></button>
          <Button size="icon" variant="ghost" onClick={() => open()} aria-label={t('profile.previewDetails') + ' ' + trip.title}><ArrowUpRight size={20}/></Button>
        </div>
        <p className="m-0 text-ui-caption text-muted-foreground">{trip.destination}</p>
        <p className="m-0 text-ui-label text-muted-foreground">{Number.isFinite(days) && days > 0 ? number(days) + ' ' + t('profile.previewDays') + ' ' : ''}{stages.loading || stages.error ? t(stages.error ? 'profile.travelUnavailable' : 'common.loading') : number(stages.items.length) + (stages.cursor ? '+ ' : ' ') + t('profile.previewActivities')}</p>
      </div>
      {stages.loading ? <div role="status" className="h-[106px] rounded-ui-md bg-muted motion-safe:animate-pulse" aria-label={t('common.loading')}/>
        : stages.error ? <div className="flex min-h-24 items-center justify-center"><Button variant="ghost" onClick={stages.reload}>{t('common.retry')}</Button></div>
        : stops.length ? <div className="relative mx-[15%] h-[106px]">
          {stops.length > 1 && <svg aria-hidden="true" viewBox="0 0 300 60" preserveAspectRatio="none" className="absolute inset-x-0 top-0 h-[60px] w-full opacity-60"><path d={stops.length === 4 ? 'M0 6 L92 50 Q100 54 108 50 L192 10 Q200 6 208 10 L300 54' : stops.length === 3 ? 'M0 6 C42 6 86 54 150 54 S254 6 300 6' : 'M0 6 C75 6 210 54 300 54'} fill="none" stroke="currentColor" strokeDasharray="5 4" strokeWidth="2" vectorEffect="non-scaling-stroke"/></svg>}
          {stops.map((stop, i) => {
            const name = stop.placeName || stop.note.trim().split('\n')[0] || t('profile.previewDay') + ' ' + number(Math.round((Date.parse(stop.day)-Date.parse(trip.startDate))/86400000)+1)
            return <button key={stop.id} type="button" onClick={() => open(stop.day)} title={name} style={{ left: (stops.length === 1 ? 50 : 100 * i / (stops.length - 1)) + '%', top: i % 2 ? 48 : 0 }} className="absolute grid w-24 -translate-x-1/2 justify-items-center gap-1 border-0 bg-transparent p-0 text-inherit hover:underline focus-visible:outline-2 focus-visible:outline-ring">
              <span className="size-3 rounded-full border-2 border-current bg-card"/><span className="line-clamp-2 text-center text-ui-caption font-semibold leading-tight">{name}</span>
            </button>
          })}
        </div> : <div className="flex min-h-24 items-center justify-center"><Button variant="ghost" onClick={() => open(trip.startDate)}><Plus size={16}/>{t('profile.travelAddStage')}</Button></div>}
      <div className="flex flex-wrap items-center justify-between gap-3 border-t border-dashed border-border-subtle pt-3">
        <div className="flex min-w-0 items-center gap-2 text-muted-foreground">
          <span className="flex -space-x-2">{people.slice(0, 4).map(name => <span key={name} title={name} className="grid size-8 shrink-0 place-items-center rounded-full border-2 border-card bg-accent text-xs font-semibold text-primary">{name ? name.slice(0, 1).toUpperCase() : <UserRound size={16}/>}</span>)}</span>
          <small>{members.error || members.loading ? t(members.error ? 'profile.travelUnavailable' : 'common.loading') : number(people.length) + ' ' + t('profile.previewPeople')}</small>
        </div>
        <Button variant="ghost" className="text-primary" onClick={() => open()}>{t('profile.previewItinerary')}<ArrowRight size={16}/></Button>
      </div>
    </div>
  </article>
}
