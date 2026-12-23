import type { ReactNode } from 'react'
import { useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import type { TravelTrip } from '../api/travelPassport'
import { tripDateRange, tripProgress } from '../utils/journeyStops'
import TravelCover from './TravelCover'

export default function ProfileCurrentTrip({ trip, photo, actions }: { trip: TravelTrip; photo?: string; actions?: ReactNode }) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const progress = tripProgress(trip)
  return <section aria-label={t('profile.travelCurrentTrip')} className="flex min-w-0 flex-wrap items-center gap-3.5 rounded-ui-xl bg-foreground px-ui-4 py-3.5 text-white">
    {photo && <TravelCover src={photo} className="size-16 shrink-0 rounded-ui-md" />}
    <div className="grid min-w-0 flex-1 basis-50 gap-0.75 wrap-anywhere">
      <p className="m-0 flex items-center gap-1.75 text-ui-label font-semibold text-amber-300">
        <span aria-hidden="true" className="size-2 shrink-0 rounded-full bg-(--soco-orange)" />
        <span>{progress
          ? t('profile.journeyAt', { place: trip.destination }) + ' · ' + t('profile.journeyDay', { day: progress.day, total: progress.total })
          : t('profile.travelCurrentTrip') + ' · ' + trip.destination}</span>
      </p>
      <strong className="text-ui-subtitle font-bold">{trip.title}</strong>
      <p className="m-0 text-ui-label text-white/80">
        {[tripDateRange(trip, locale), trip.lookingForCompanion ? t('profile.journeyLooking') : ''].filter(Boolean).join(' · ')}
      </p>
    </div>
    {actions && <div className="flex flex-wrap gap-ui-2 text-ui-body font-semibold app-mobile:basis-full app-mobile:[&>button]:flex-1">{actions}</div>}
  </section>
}
