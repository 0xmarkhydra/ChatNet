import { Suspense, useEffect, useState, type ReactNode } from 'react'
import { ChevronRight, Heart, PenLine } from 'lucide-react'
import { formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { cn } from '@/shared/lib/utils'
import type { ProfileRequest } from '../api/profile'
import type { TravelTrip } from '../api/travelPassport'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import type { TravelPrivateState } from '../hooks/useTravelPrivate'
import type { useTravelTripPages } from '../hooks/useTravelTripPages'
import { featuredTrip, nextBadge } from '../utils/travelDashboard'
import { travelBadgeProgress } from '../utils/travelBadgeProgress'
import { earnedTravelBadges, travelBadgeCodes } from '../utils/travelBadgeLevels'
import JourneyBadgeArt from './JourneyBadgeArt'
import { journeyEvents } from './JourneyHighlights'
import { MiniMap } from './JourneyShowcase'
import JourneyTripTicket from './JourneyTripTicket'
import { badgeStyles } from './ProfileTravelCollection'
import ProfileTravelManager from './ProfileTravelManager'
import TravelCover from './TravelCover'

type Props = {
  request: ProfileRequest
  username: string
  sessionKey: string
  passport: TravelPassportState
  privateData: TravelPrivateState
  tripPages: ReturnType<typeof useTravelTripPages>
  placesCount: number
  coverFor: (destination: string, start: string, end: string) => string | undefined
  memoryAction: ReactNode
  journal: ReactNode
  openTrip: (id: string, day?: string) => void
  go: (tab: 'places' | 'trips' | 'timeline' | 'badges' | 'passport') => void
}

const card = 'flex min-w-0 flex-col gap-3 rounded-ui-xl border border-solid border-border-subtle bg-card p-5'

function TileHeader({ title, onOpen }: { title: string; onOpen: () => void }) {
  return <div className="flex items-center justify-between gap-2">
    <h3 className="m-0 min-w-0 text-ui-body font-semibold wrap-anywhere">{title}</h3>
    <Button variant="ghost" size="icon" className="-my-2 -me-2 shrink-0 text-muted-foreground" aria-label={title} onClick={onOpen}><ChevronRight /></Button>
  </div>
}

export default function JourneyDashboard({ request, username, sessionKey, passport, privateData, tripPages, placesCount, coverFor, memoryAction, journal, go, openTrip }: Props) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const data = passport.data
  const [today] = useState(() => new Date().toLocaleDateString('sv'))
  const number = (value: number | null | undefined) => value == null ? '—' : formatUiNumber(value, locale)

  // Trip pages are ordered by id, so every page is needed to find the nearest trip.
  const { cursor, busy, error, more } = tripPages
  useEffect(() => { if (cursor && !busy && !error) void more() }, [cursor, busy, error, more])
  const trips: TravelTrip[] = tripPages.trips.length ? tripPages.trips : data?.trips ?? []
  const trip = featuredTrip(data?.currentTrip ? [{ ...data.currentTrip, current: true }, ...trips] : trips, today)

  const provinces = data?.provincesVisited ?? null
  const provincesTotal = data?.provincesTotal ?? null
  const regions = new Intl.DisplayNames([locale], { type: 'region' })
  const countries = (data?.countries ?? []).filter(c => /^[A-Z]{2}$/.test(c.code))
  const visited = new Set(journeyEvents(passport, locale).map(visit => visit.code))
  const provinceNames = new Map(passport.catalog?.provinces.map(province => [province.code, province.name]))
  const wishes = privateData.wishes.filter(code => !visited.has(code)).flatMap(code => {
    const name = provinceNames.get(code) ?? (/^[A-Z]{2}$/.test(code) ? regions.of(code) : undefined)
    return name ? [{ code, name }] : []
  })

  const codes = [...badgeStyles.keys()]
  const progressOf = (code: string) => data ? travelBadgeProgress(code, data) : null
  const code = nextBadge(codes, data?.badges ?? [], value => { const step = progressOf(value); return step ? step.current / step.total : 0 })
  const badge = badgeStyles.get(code)!
  const step = progressOf(code)
  const earned = (data?.badges?.filter(value => badgeStyles.has(value)).length ?? 0) + (data ? earnedTravelBadges(data).length : 0)
  const badgeTotal = codes.length + (data?.badgeLevels ? travelBadgeCodes.length : 0)

  return <div className="@container grid min-w-0 gap-4">
    <div className="flex flex-wrap items-center justify-between gap-3">
      <h2 className="m-0 text-ui-display font-bold">{t('profile.travelOverview')}</h2>
      <div className="flex flex-wrap gap-2">
        <ProfileTravelManager createOnOpen outline onCreated={openTrip} coverFor={coverFor} sessionKey={sessionKey} request={request} username={username} passport={passport} />
        {memoryAction}
        <Button variant="outline" size="lg" onClick={() => go('timeline')}><PenLine />{t('profile.travelWrite')}</Button>
      </div>
    </div>

    {trip ? <JourneyTripTicket key={trip.id} trip={trip} request={request} today={today} cover={trip.cover?.url ?? coverFor(trip.destination, trip.startDate, trip.endDate)} open={day => openTrip(trip.id, day)} /> : (
      <section className={cn(card, 'items-center py-10 text-center')}>
        <strong role="status" className="text-ui-section">{t(tripPages.error ? 'profile.travelUnavailable' : tripPages.busy ? 'common.loading' : 'profile.noTrips')}</strong>
        {tripPages.error && <Button variant="outline" onClick={tripPages.retry}>{t('common.retry')}</Button>}
      </section>
    )}

    <div className="grid min-w-0 gap-4 @2xl:grid-cols-3">
      <section className={card}>
        <TileHeader title={t('profile.dashExplore')} onOpen={() => go('places')} />
        <p className="m-0 flex flex-wrap items-baseline gap-2">
          <strong className="text-4xl font-bold tabular-nums">{number(provinces)}</strong>
          <span className="text-ui-caption text-muted-foreground">/ {number(provincesTotal)} {t('profile.visitedProvinces')}</span>
        </p>
        {data?.provinces != null && <>
          <div role="img" aria-label={t('profile.visitedProvinces') + ' ' + number(provinces) + ' / ' + number(provincesTotal)} className="h-64">
            <Suspense fallback={null}>
              <MiniMap visited={new Set(data.provinces.map(v => v.code))} />
            </Suspense>
          </div>
          <p className="m-0 text-ui-caption text-muted-foreground">{t('profile.travelMapApproximate')} <a href="https://data.humdata.org/dataset/cod-ab-vnm" target="_blank" rel="noreferrer" className="text-primary underline">GSO / OCHA HDX (CC BY-IGO)</a></p>
        </>}
        <span className="text-ui-caption text-muted-foreground">{t('profile.dashMapHint')}</span>
      </section>
      <section className={card}>
        <TileHeader title={t('profile.dashWorld')} onOpen={() => go('passport')} />
        <p className="m-0 flex flex-wrap items-baseline gap-2">
          <strong className="text-4xl font-bold tabular-nums">{number(data?.countriesCount)}</strong>
          <span className="text-ui-caption text-muted-foreground">{t('profile.visitedCountries')}, {number(placesCount)} {t('profile.travelPlaces')}</span>
        </p>
        {countries.length > 0 && <ul className="m-0 flex list-none flex-wrap gap-3 p-0">
          {countries.slice(0, 4).map(c => { const name = regions.of(c.code) ?? c.code; return <li key={c.code} className="grid w-14 justify-items-center gap-1 text-center">
            <TravelCover destination={name} src={coverFor(name, '', '')} className="size-11 rounded-full" />
            <span className="w-full truncate text-ui-caption text-muted-foreground" title={name}>{name}</span>
          </li> })}
        </ul>}
      </section>
      <section className={card}>
        <TileHeader title={t('profile.dashNextBadge')} onOpen={() => go('badges')} />
        {data?.badges == null ? <p className="m-0 text-ui-label text-muted-foreground">{t('profile.badgesUnavailable')}</p> : <>
          <div className="flex items-center gap-3">
            <span className="relative grid size-18 shrink-0 place-items-center">
              <svg viewBox="0 0 72 72" aria-hidden="true" className={cn('absolute inset-0 size-full -rotate-90', badge.tint)}>
                <circle cx="36" cy="36" r="32" fill="none" strokeWidth="6" className="stroke-muted" />
                {step && <circle cx="36" cy="36" r="32" fill="none" stroke="currentColor" strokeWidth="6" strokeLinecap="round" pathLength="100" strokeDasharray={(data.badges.includes(code) ? 100 : step.current / step.total * 100) + ' 100'} />}
              </svg>
              <JourneyBadgeArt Icon={badge.Icon} shape={badge.shape} tint={badge.tint} earned={data.badges.includes(code) || !!step && step.current > 0} className="w-11" />
            </span>
            <div className="grid min-w-0 flex-1 gap-1">
              <strong className="wrap-anywhere">{t(badge.label)}</strong>
              {step && !data.badges.includes(code) && <span className="text-ui-caption text-muted-foreground">{t('profile.dashBadgeLeft', { count: step.total - step.current })}</span>}
            </div>
          </div>
          <span className="mt-auto text-ui-caption text-muted-foreground">{t('profile.dashBadgeUnlocked', { earned: number(earned), total: number(badgeTotal) })}</span>
        </>}
      </section>
    </div>

    <div className="grid min-w-0 gap-4 @2xl:grid-cols-2">
      <section className={card}>
        <TileHeader title={t('profile.travelWish')} onOpen={() => go('places')} />
        {wishes.length > 0 ? <ul className="m-0 grid list-none gap-2 p-0">
          {wishes.slice(0, 3).map(place => <li key={place.code} className="flex min-w-0 items-center gap-3">
            <TravelCover destination={place.name} src={coverFor(place.name, '', '')} className="size-12 shrink-0 rounded-ui-md" />
            <strong className="min-w-0 flex-1 truncate">{place.name}</strong>
            <span aria-hidden="true" className="grid size-8 shrink-0 place-items-center rounded-ui-md bg-rose-50 text-rose-700 dark:bg-rose-950"><Heart size={16} className="fill-current" /></span>
          </li>)}
        </ul> : <div role="status" className="grid justify-items-start gap-2 text-ui-label text-muted-foreground">
          <p className="m-0">{t(privateData.error ? 'profile.travelUnavailable' : privateData.loading ? 'common.loading' : 'profile.dashWishEmpty')}</p>
          {privateData.error && <Button variant="outline" onClick={privateData.retry}>{t('common.retry')}</Button>}
        </div>}
      </section>
      {journal}
    </div>
  </div>
}
