import type { ReactNode } from 'react'
import { formatUiDate, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import type { TravelTrip } from '../api/travelPassport'
import { tripProgress } from '../utils/journeyStops'

export default function ProfileCurrentTrip({ trip, actions }: { trip: TravelTrip; actions?: ReactNode }) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const progress = tripProgress(trip)
  const format = (day: string) => formatUiDate(day + 'T00:00:00Z', locale, { dateStyle: 'medium', timeZone: 'UTC' })
  return <section aria-label={t('profile.travelCurrentTrip')} className="flex min-w-0 flex-wrap items-center justify-between gap-ui-3 rounded-ui-lg bg-slate-900 p-ui-4 text-white">
    <div className="grid min-w-0 flex-1 basis-60 gap-ui-1 wrap-anywhere">
      <p className="m-0 flex items-center gap-ui-2 text-ui-label font-semibold">
        <span aria-hidden="true" className="size-2 shrink-0 rounded-full bg-(--soco-orange)" />
        <span>{progress
          ? t('profile.journeyAt', { place: trip.destination }) + ' · ' + t('profile.journeyDay', { day: progress.day, total: progress.total })
          : t('profile.travelCurrentTrip') + ' · ' + trip.destination}</span>
      </p>
      <strong className="text-ui-subtitle">{trip.title}</strong>
      <p className="m-0 text-ui-label text-white/80">
        {format(trip.startDate)} – {format(trip.endDate)}
        {trip.lookingForCompanion && ' · ' + t('profile.travelCompanion')}
      </p>
    </div>
    {actions && <div className="flex flex-wrap gap-ui-2 text-ui-body font-semibold">{actions}</div>}
  </section>
}
