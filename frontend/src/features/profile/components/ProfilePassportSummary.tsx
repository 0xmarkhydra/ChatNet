import { Globe2, MapPinned, Route, Users } from 'lucide-react'
import { formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'

import type { TravelPassportState } from '../hooks/useTravelPassport'

type Props = { passport?: TravelPassportState; friendCount?: number; activeFriends?: number; compact?: boolean; visitor?: boolean }

export default function ProfilePassportSummary({ friendCount, activeFriends, compact, passport }: Props) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const data = passport?.data
  const cards = [
    { id: 'provinces', label: t('profile.visitedProvinces'), Icon: MapPinned, tone: 'border-indigo-200 bg-indigo-50 text-indigo-900', count: data?.provincesVisited ?? undefined },
    { id: 'countries', label: t('profile.visitedCountries'), Icon: Globe2, tone: 'border-orange-200 bg-orange-50 text-orange-900', count: data?.countriesCount ?? undefined },
    { id: 'trips', label: t('profile.sharedTrips'), Icon: Route, tone: 'border-emerald-200 bg-emerald-50 text-emerald-900', count: data?.tripsCount ?? undefined },
    { id: 'friends', label: t('contacts.friends'), Icon: Users, tone: 'border-amber-200 bg-amber-50 text-amber-900', count: friendCount },
  ]
  const visible = cards
  const provinceTotal = data?.provincesTotal
  const provinceCount = data?.provincesVisited
  const hasProgress = provinceTotal != null && provinceTotal > 0 && provinceCount != null && provinceCount <= provinceTotal
  return <div>{passport?.error && <button type="button" className="mx-auto block min-h-control-touch text-sm text-primary underline" onClick={passport.retry}>{t('common.retry')}</button>}<dl className={compact ? 'mx-auto my-3 grid w-full max-w-xl grid-cols-2 gap-2 px-3' : 'mx-auto my-5 grid w-full max-w-6xl grid-cols-2 gap-3 px-4 app-wide:grid-cols-4'}>
    {visible.map(({ id, label, Icon, tone, count }) => <div key={id} className={`flex min-w-0 flex-col rounded-ui-xl border ${tone} ${compact ? 'items-center p-2 text-center' : 'items-start px-5 py-4'}`}>
      <dt className="contents"><Icon aria-hidden="true" className={compact ? 'hidden' : 'mb-2 size-10 rounded-xl bg-white/80 p-2'} /><span className="order-2 text-sm font-semibold wrap-anywhere">{label}</span></dt>
      <dd className={`m-0 font-extrabold leading-tight tabular-nums ${compact ? 'text-2xl' : 'text-4xl'}`}>{passport?.busy && id !== 'friends' ? <span aria-label={t('common.loading')} className="inline-block h-6 w-12 animate-pulse rounded bg-current/10 motion-reduce:animate-none" /> : count === undefined ? <span aria-label={t('profile.travelUnavailable')}>—</span> : <>{formatUiNumber(count, locale)}{id === 'provinces' && data?.provincesTotal != null && <span className="text-sm font-semibold"> / {formatUiNumber(data.provincesTotal, locale)}</span>}</>}</dd>
      {id === 'provinces' && hasProgress && <dd className="order-3 m-0 mt-2 w-full"><progress aria-label={t('profile.visitedProvinces')} value={provinceCount ?? 0} max={provinceTotal ?? 1} className="block h-2 w-full accent-indigo-600" /></dd>}
      {!compact && <dd className="order-3 m-0 mt-2 min-h-5 text-xs">{count === undefined ? t('profile.travelUnavailable') : id === 'friends' && activeFriends !== undefined ? t('profile.travelOnline', { count: activeFriends }) : null}</dd>}
    </div>)}
  </dl>{data?.geographyStatus === 'partial' && <p className="mx-auto max-w-6xl px-ui-4 text-sm text-muted-foreground">{t('profile.travelPartial')}</p>}</div>
}