import { Award, Compass, Globe, MapPin, Mountain, Route } from 'lucide-react'
import { formatUiDate, formatUiNumber, useUiLocale, useUiTranslation, type UiCopyKey } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import type { TravelPassportState } from '../hooks/useTravelPassport'

const badgeStyles = new Map<string, { label: UiCopyKey; Icon: typeof Award; surface: string; icon: string }>([
  ['first_checkin', { label: 'profile.badgeFirstCheckin', Icon: MapPin, surface: 'bg-accent', icon: 'bg-primary text-primary-foreground' }],
  ['ten_provinces', { label: 'profile.badgeTenProvinces', Icon: Compass, surface: 'bg-warning/10', icon: 'bg-warning/20 text-warning' }],
  ['all_vietnam', { label: 'profile.badgeAllVietnam', Icon: Mountain, surface: 'bg-success/10', icon: 'bg-success/20 text-success' }],
  ['three_countries', { label: 'profile.badgeThreeCountries', Icon: Globe, surface: 'bg-info/10', icon: 'bg-info/20 text-info' }],
  ['five_shared_trips', { label: 'profile.badgeFiveTrips', Icon: Route, surface: 'bg-accent', icon: 'bg-primary text-primary-foreground' }],
])

const tripGrid = 'grid grid-cols-1 @sm:grid-cols-2 @xl:grid-cols-3 gap-ui-4'
const tripSurfaces = ['bg-accent text-primary', 'bg-success/10 text-success', 'bg-info/10 text-info']

export default function ProfileTravelCollection({ kind, passport }: { kind: 'badges' | 'trips'; passport?: TravelPassportState }) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const badges = kind === 'badges'
  const data = passport?.data
  const badgeItems = data?.badges?.flatMap(code => {
    const badge = badgeStyles.get(code)
    return badge ? [{ code, ...badge }] : []
  })
  const trips = data?.trips
  const available = badges ? data?.badges != null : trips != null
  const formatDate = (day: string) => {
    const date = new Date(day + 'T00:00:00Z')
    return Number.isNaN(date.getTime()) ? day : formatUiDate(date, locale, { dateStyle: 'medium', timeZone: 'UTC' })
  }
  const duration = (start: string, end: string) => {
    const days = (Date.parse(end + 'T00:00:00Z') - Date.parse(start + 'T00:00:00Z')) / 86400000 + 1
    return Number.isSafeInteger(days) && days > 0 ? formatUiNumber(days, locale, { style: 'unit', unit: 'day', unitDisplay: 'short' }) : null
  }

  return <section className={badges ? 'grid min-w-0 gap-ui-4 rounded-ui-xl border border-solid border-border-subtle bg-card p-ui-4 sm:p-ui-6' : '@container grid min-w-0 gap-ui-4'}>
    <h2 className="m-0 text-ui-page font-bold leading-tight text-foreground">{t(badges ? 'profile.travelBadges' : 'profile.featuredTrips')}</h2>
    {passport?.busy && !data ? <div role="status" aria-busy="true" aria-label={t('common.loading')} className={badges ? 'grid grid-cols-2 gap-ui-3' : tripGrid}>
      {Array.from({ length: badges ? 4 : 3 }, (_, index) => <div key={index} aria-hidden="true" className={badges ? "h-32 rounded-ui-lg bg-accent motion-safe:animate-pulse" : "overflow-hidden rounded-ui-xl border border-solid border-border-subtle bg-card"}>{!badges && <><div className="aspect-[8/5] bg-accent motion-safe:animate-pulse" /><div className="grid gap-ui-2 p-ui-4"><div className="h-4 w-3/4 rounded bg-muted motion-safe:animate-pulse" /><div className="h-3 w-1/2 rounded bg-muted motion-safe:animate-pulse" /><div className="h-3 w-2/3 rounded bg-muted motion-safe:animate-pulse" /></div></>}</div>)}
    </div> : passport?.error && !data ? <div role="status" className="grid justify-items-start gap-ui-3 rounded-ui-lg border border-solid border-border-subtle bg-card p-ui-4">
      <p className="m-0 text-ui-body text-muted-foreground">{t('profile.travelUnavailable')}</p><Button variant="outline" onClick={passport.retry}>{t('common.retry')}</Button>
    </div> : badges && badgeItems?.length ? <ul className="m-0 grid list-none grid-cols-2 gap-ui-3 p-0">
      {badgeItems.map(({ code, label, Icon, surface, icon }) => <li key={code} className={`flex min-w-0 flex-col items-start gap-ui-3 rounded-ui-lg p-ui-3 ${surface}`}>
        <span className={`grid size-control-md shrink-0 place-items-center rounded-ui-md ${icon}`}><Icon aria-hidden="true" className="size-icon-md" /></span>
        <span className="wrap-anywhere text-ui-body font-semibold leading-tight text-foreground">{t(label)}</span>
      </li>)}
    </ul> : !badges && trips?.length ? <ul className={`${tripGrid} m-0 list-none p-0`}>
      {trips.map((trip, index) => {
        const days = duration(trip.startDate, trip.endDate)
        return <li key={trip.id} className="min-w-0 overflow-hidden rounded-ui-xl border border-solid border-border-subtle bg-card">
          <div className={`relative grid aspect-[8/5] place-items-center overflow-hidden ${tripSurfaces[index % tripSurfaces.length]}`}>
            <Mountain aria-hidden="true" className="size-16 opacity-70" strokeWidth={1.25} />
            {days && <span className="absolute start-ui-3 top-ui-3 rounded-full bg-card px-ui-3 py-ui-1 text-ui-caption font-semibold text-foreground">{days}</span>}
          </div>
          <div className="grid min-w-0 gap-ui-2 p-ui-4">
            <h3 className="m-0 wrap-anywhere text-ui-body font-bold leading-tight text-foreground">{trip.title}</h3>
            <p className="m-0 flex min-w-0 items-start gap-ui-1 text-ui-label text-muted-foreground"><MapPin aria-hidden="true" className="mt-0.5 size-icon-sm shrink-0" /><span className="wrap-anywhere">{trip.destination}</span></p>
            <p className="m-0 wrap-anywhere text-ui-caption text-muted-foreground"><time dateTime={trip.startDate}>{formatDate(trip.startDate)}</time> – <time dateTime={trip.endDate}>{formatDate(trip.endDate)}</time></p>
          </div>
        </li>
      })}
    </ul> : <div className="flex min-h-24 items-center gap-ui-3 rounded-ui-lg border border-solid border-border-subtle bg-card p-ui-4">
      <Compass aria-hidden="true" className="size-icon-lg shrink-0 text-primary" />
      <p className="m-0 text-ui-body text-muted-foreground">{t(available ? (badges ? 'profile.badgesEmpty' : 'profile.tripsEmpty') : (badges ? 'profile.badgesUnavailable' : 'profile.tripsUnavailable'))}</p>
    </div>}
  </section>
}