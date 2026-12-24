import { CalendarDays, MapPin, Route } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { formatUiDate, formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import type { ProfileRequest } from '../api/profile'
import type { TravelTrip } from '../api/travelPassport'
import { readStages } from '../api/travelResources'
import { useTravelResources } from '../hooks/useTravelResources'
import { daysUntil } from '../utils/travelDashboard'
import { tripDays } from '../utils/travelYear'
import { splitPlaceLabel } from '../utils/travelEntries'
import TravelCover from './TravelCover'

export default function JourneyTripTicket({ trip, request, cover, today, open }: {
  trip: TravelTrip; request: ProfileRequest; cover?: string; today: string; open: (day?: string) => void
}) {
  const t = useUiTranslation(), locale = useUiLocale()
  const stages = useTravelResources((signal, after) => readStages(request, trip.id, signal, after))
  const date = (day: string, options: Intl.DateTimeFormatOptions = { dateStyle: 'medium' }) => formatUiDate(day, locale, { ...options, timeZone: 'UTC' })
  const number = (value: number) => formatUiNumber(value, locale)
  const left = daysUntil(trip.startDate, today)
  const status = trip.endDate < today ? t('profile.travelFinished') : left > 0 ? t('profile.dashDaysLeft', { count: left }) : t('profile.travelOngoingTrip')
  const byDay = new Map<string, string[]>()
  for (const stage of [...stages.items].sort((a, b) => a.day.localeCompare(b.day) || a.id.localeCompare(b.id))) {
    const name = stage.placeName || stage.note.trim().split('\n')[0]
    byDay.set(stage.day, [...(byDay.get(stage.day) ?? []), name])
  }
  const days = tripDays(trip.startDate, trip.endDate)

  return <section className="@container min-w-0">
    <div className="grid min-w-0 overflow-hidden rounded-ui-xl border border-solid border-border-subtle bg-card @2xl:grid-cols-[minmax(0,1.8fr)_minmax(0,1fr)]">
      <div className="relative isolate flex min-h-60 flex-col justify-end gap-2 overflow-hidden rounded-ui-xl p-6 text-white @2xl:min-h-80">
        <TravelCover dark src={cover} destination={trip.destination} className="absolute inset-0 -z-20 size-full" />
        <div className="absolute inset-0 -z-10 bg-linear-to-t from-black/80 to-transparent" />
        <span className="absolute start-5 top-5 flex items-center gap-2 rounded-full bg-card px-4 py-1.5 text-ui-label font-semibold text-primary"><CalendarDays size={15} aria-hidden="true" />{status}</span>
        <h3 className="m-0 line-clamp-2 text-4xl font-bold tracking-tight text-white wrap-anywhere">{trip.title}</h3>
        <p className="m-0 flex flex-wrap items-center gap-x-4 gap-y-1 text-sm font-semibold">
          <span className="flex items-center gap-1.5"><CalendarDays size={15} aria-hidden="true" />{date(trip.startDate)} – {date(trip.endDate)}</span>
          <span className="flex min-w-0 items-center gap-1.5"><MapPin size={15} className="shrink-0" aria-hidden="true" /><span className="line-clamp-1 wrap-anywhere">{splitPlaceLabel(trip.destination).name}</span></span>
        </p>
      </div>
      <div className="relative flex min-w-0 flex-col justify-between gap-5 border-0 border-t-2 border-dashed border-border-subtle p-6 @2xl:border-t-0 @2xl:border-s-2">
        <span aria-hidden="true" className="absolute -start-4 -top-4 hidden size-8 rounded-full bg-background @2xl:block" />
        <span aria-hidden="true" className="absolute -start-4 -bottom-4 hidden size-8 rounded-full bg-background @2xl:block" />
        <div className="grid gap-4">
          <div className="flex items-baseline justify-between gap-2">
            <h4 className="m-0 text-ui-page font-bold">{t('profile.previewItinerary')}</h4>
            {days > 0 && <span className="text-ui-caption text-muted-foreground">{t('profile.tripDays', { count: days })}</span>}
          </div>
          {stages.loading && !stages.items.length ? <p role="status" className="m-0 text-ui-label text-muted-foreground">{t('common.loading')}</p>
            : stages.error && !stages.items.length ? <div role="status" className="grid justify-items-start gap-2 text-ui-label text-muted-foreground">
              <p className="m-0">{t('profile.travelUnavailable')}</p>
              <Button variant="outline" onClick={stages.reload}>{t('common.retry')}</Button>
            </div>
              : !byDay.size ? <p className="m-0 text-ui-label text-muted-foreground">{t('profile.tripNoStages')}</p>
                : <ol className="m-0 ms-1.5 grid list-none p-0">
                  {[...byDay].slice(0, 3).map(([day, names]) => <li key={day} className="relative border-0 border-s-2 border-dashed border-primary/30 pb-4 ps-5 last:border-transparent last:pb-0">
                    <span aria-hidden="true" className="absolute -start-2 top-1 size-3.5 rounded-full border-2 border-solid border-card bg-primary" />
                    <button type="button" onClick={() => open(day)} className="grid w-full min-w-0 cursor-pointer gap-1 border-0 bg-transparent p-0 text-start text-foreground hover:text-primary focus-visible:outline-2 focus-visible:outline-primary">
                      <strong className="text-ui-body">{t('profile.tripDayNumber', { count: number(daysUntil(day, trip.startDate.slice(0, 10)) + 1) })} · {date(day, { day: '2-digit', month: '2-digit' })}</strong>
                      <span className="line-clamp-1 text-ui-label text-muted-foreground wrap-anywhere">{names[0]}{names.length > 1 && ' +' + number(names.length - 1)}</span>
                    </button>
                  </li>)}
                </ol>}
        </div>
        <Button size="lg" className="w-full" onClick={() => open()}><Route aria-hidden="true" />{t('profile.tripOpen')}</Button>
      </div>
    </div>
  </section>
}
