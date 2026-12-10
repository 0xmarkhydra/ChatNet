import { Award, Compass, Mountain } from 'lucide-react'
import { useUiLocale, useUiTranslation, type UiCopyKey } from '@/shared/i18n/locale'
import type { TravelPassportState } from '../hooks/useTravelPassport'

const badgeLabels: Record<string, UiCopyKey> = {
  first_checkin: 'profile.badgeFirstCheckin', ten_provinces: 'profile.badgeTenProvinces',
  all_vietnam: 'profile.badgeAllVietnam', three_countries: 'profile.badgeThreeCountries',
  five_shared_trips: 'profile.badgeFiveTrips',
}

export default function ProfileTravelCollection({ kind, passport }: { kind: 'badges' | 'trips'; passport?: TravelPassportState }) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const badges = kind === 'badges'
  const Icon = badges ? Award : Mountain
  const data = passport?.data
  const items = badges ? data?.badges : data?.trips
  const formatDate = (day: string) => {
    const date = new Date(day + 'T00:00:00Z')
    return Number.isNaN(date.getTime()) ? day : new Intl.DateTimeFormat(locale, { dateStyle: 'medium', timeZone: 'UTC' }).format(date)
  }
  const available = items != null
  return <section className="grid min-w-0 gap-3 rounded-ui-xl border border-border-subtle bg-card p-5">
    <h2 className="m-0 flex items-center gap-2 text-xl font-extrabold text-foreground"><Icon aria-hidden="true" className="size-5 text-primary" />{t(badges ? 'profile.travelBadges' : 'profile.featuredTrips')}</h2>
    {passport?.busy ? <div aria-busy="true" aria-label={t('common.loading')} className="min-h-24 rounded-ui-lg bg-accent motion-safe:animate-pulse" /> :
      badges && data?.badges?.length ? <ul className="m-0 grid list-none grid-cols-2 gap-2 p-0">
        {data.badges.filter(code => code in badgeLabels).map(code => <li key={code} className="grid min-w-0 justify-items-center gap-2 rounded-ui-lg bg-amber-50 p-3 text-center text-amber-950"><Award aria-hidden="true" className="size-8" /><span className="wrap-anywhere text-sm font-semibold">{t(badgeLabels[code])}</span></li>)}
      </ul> : !badges && data?.trips?.length ? <ul className="m-0 grid list-none gap-2 p-0">
        {data.trips.map(trip => <li key={trip.id} className="flex min-w-0 items-center gap-3 rounded-ui-lg bg-emerald-50 p-3 text-emerald-950"><Mountain aria-hidden="true" className="size-9 shrink-0" /><div className="min-w-0 wrap-anywhere"><h3 className="m-0 font-bold">{trip.title}</h3><p className="m-0 text-sm">{trip.destination}</p><p className="m-0 text-xs">{formatDate(trip.startDate)} – {formatDate(trip.endDate)}</p></div></li>)}
      </ul> : <div className={`flex min-h-24 items-center gap-4 rounded-ui-lg p-4 ${badges ? 'bg-amber-50 text-amber-950' : 'bg-emerald-50 text-emerald-950'}`}>
        <Compass aria-hidden="true" className="size-12 shrink-0 opacity-60" />
        <p className="m-0 text-sm">{t(available ? (badges ? 'profile.badgesEmpty' : 'profile.tripsEmpty') : (badges ? 'profile.badgesUnavailable' : 'profile.tripsUnavailable'))}</p>
      </div>}
  </section>
}
