import { formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { cn } from '@/shared/lib/utils'
import type { TravelPassport } from '../api/travelPassport'

type Props = { passport: TravelPassport | null; tripCount?: number | null; friendCount?: number; stacked?: boolean }

/** Null counts are hidden or unavailable, so they are left out instead of shown as zero. */
export default function ProfileTravelStats({ passport, tripCount, friendCount, stacked = false }: Props) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const total = passport?.provincesTotal
  const stats = [
    { key: 'profile.statFriends', count: friendCount },
    { key: 'profile.statTrips', count: tripCount ?? passport?.tripsCount },
    { key: 'profile.statProvinces', count: passport?.provincesVisited, suffix: total ? '/' + formatUiNumber(total, locale) : '' },
    { key: 'profile.statCountries', count: passport?.countriesCount },
  ] as const
  const visible = stats.flatMap(stat => stat.count ? [{ ...stat, count: stat.count }] : [])
  if (!visible.length) return null
  return <ul role="list" data-slot="profile-travel-stats" className={cn('m-0 list-none p-0', stacked ? 'mt-ui-3 grid auto-cols-fr grid-flow-col gap-ui-1' : 'mt-ui-2 flex flex-wrap gap-x-ui-5 gap-y-ui-1')}>
    {visible.map(stat => <li key={stat.key} className={stacked ? 'grid min-w-0 gap-0.5' : 'flex items-baseline gap-1.25'}>
      <strong className="text-ui-subtitle font-bold text-foreground tabular-nums">{formatUiNumber(stat.count, locale)}{'suffix' in stat && stat.suffix}</strong>{' '}
      <span className="text-ui-label text-muted-foreground">{t(stat.key, { count: stat.count })}</span>
    </li>)}
  </ul>
}
