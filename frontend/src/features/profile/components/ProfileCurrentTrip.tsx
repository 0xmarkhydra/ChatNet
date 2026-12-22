import { MapPin } from 'lucide-react'
import { useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import type { TravelTrip } from '../api/travelPassport'

export default function ProfileCurrentTrip({ trip }: { trip?: TravelTrip | null }) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  if (!trip) return null
  const format = (day: string) => {
    const date = new Date(day + 'T00:00:00Z')
    return Number.isNaN(date.getTime()) ? day : new Intl.DateTimeFormat(locale, { dateStyle: 'medium', timeZone: 'UTC' }).format(date)
  }
  return <div className="mx-auto flex w-full max-w-6xl items-center gap-3 px-ui-4 py-ui-2">
    <div className="flex w-full min-w-0 items-center gap-3 rounded-ui-lg border border-emerald-200 bg-emerald-50 p-ui-3 text-emerald-950">
      <MapPin aria-hidden="true" className="size-8 shrink-0" />
      <div className="min-w-0 wrap-anywhere">
        <p className="m-0 text-xs font-semibold">{t('profile.travelCurrentTrip')}</p>
        <strong>{trip.title} · {trip.destination}</strong>
        <p className="m-0 text-sm">{format(trip.startDate)} – {format(trip.endDate)}</p>
        {trip.lookingForCompanion && <span className="text-xs font-semibold">{t('profile.travelCompanion')}</span>}
      </div>
    </div>
  </div>
}
