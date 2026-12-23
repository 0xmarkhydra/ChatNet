import { useUiTranslation } from '@/shared/i18n/locale'
import { cn } from '@/shared/lib/utils'
import type { TravelPassport } from '../api/travelPassport'

/** Null counts are hidden or unavailable, so they are left out instead of shown as zero. */
export default function ProfileTravelStats({ passport, tripCount, friendCount, className }: { passport: TravelPassport | null; tripCount?: number | null; friendCount?: number; className?: string }) {
  const t = useUiTranslation()
  const trips = tripCount ?? passport?.tripsCount
  const stats = [
    friendCount ? t('profile.heroFriendCount', { count: friendCount }) : '',
    trips ? t('profile.statTrips', { count: trips }) : '',
    passport?.provincesVisited
      ? passport.provincesTotal
        ? t('profile.statProvincesOf', { visited: passport.provincesVisited, total: passport.provincesTotal })
        : t('profile.statProvinces', { count: passport.provincesVisited })
      : '',
    passport?.countriesCount ? t('profile.statCountries', { count: passport.countriesCount }) : '',
  ].filter(Boolean)
  if (!stats.length) return null
  return <ul role="list" data-slot="profile-travel-stats" className={cn('m-0 mt-ui-1 flex list-none flex-wrap gap-x-ui-4 gap-y-ui-1 p-0 text-ui-body font-semibold text-foreground', className)}>
    {stats.map(stat => <li key={stat}>{stat}</li>)}
  </ul>
}
