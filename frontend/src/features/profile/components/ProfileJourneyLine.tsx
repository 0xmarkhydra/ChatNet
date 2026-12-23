import { formatUiDate, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { cn } from '@/shared/lib/utils'
import { Button } from '@/shared/ui/button'
import type { ProfileJourneyState } from '../hooks/useProfileJourney'
import ProfileCurrentTrip from './ProfileCurrentTrip'
import TravelCover from './TravelCover'

type Props = {
  journey: ProfileJourneyState
  className?: string
  sharedProvinces?: number
  onOpenTravel: () => void
  onSelect: () => void
  onCheckIn?: () => void
  onAskJoin?: () => void
}

export default function ProfileJourneyLine({ journey, className, sharedProvinces, onOpenTravel, onSelect, onCheckIn, onAskJoin }: Props) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const { stops, selected, select, currentTrip } = journey
  if (!stops.length && !sharedProvinces) return null
  return <div data-slot="profile-journey" className={cn('grid min-w-0 gap-ui-4 bg-card py-ui-3', className)}>
    {currentTrip && <ProfileCurrentTrip trip={currentTrip} actions={<>
      {onCheckIn && <Button size="lg" onClick={onCheckIn}>{t('profile.checkinShort')}</Button>}
      {onAskJoin && currentTrip.lookingForCompanion && <Button size="lg" onClick={onAskJoin}>{t('profile.journeyAskJoin')}</Button>}
      <Button size="lg" variant="secondary" onClick={onOpenTravel}>{t('profile.travelViewJourney')}</Button>
    </>} />}
    {sharedProvinces ? <p className="m-0 text-ui-body font-semibold text-primary">{t('profile.journeyShared', { count: sharedProvinces })}</p> : null}
    {stops.length > 0 && <section aria-label={t('profile.travelTrips')} className="min-w-0">
      <div className="flex items-center justify-between gap-ui-2 text-ui-body font-semibold">
        <h2 className="m-0 text-ui-subtitle font-semibold text-foreground">{t('profile.travelTrips')}</h2>
        <Button variant="ghost" size="lg" className="px-ui-2 text-primary" onClick={onOpenTravel}>{t('profile.travelViewAll')}</Button>
      </div>
      <ol role="list" className="m-0 flex list-none overflow-x-auto overscroll-x-contain p-0 pb-ui-2">
        {stops.map(({ trip, planned, current, photo }) => {
          const active = selected?.id === trip.id
          return <li key={trip.id} className="relative w-28 shrink-0 before:absolute before:top-9 before:left-1/2 before:w-full before:border-0 before:border-t-2 before:border-dashed before:border-border last:before:hidden">
            <button type="button" aria-pressed={active} title={trip.title}
              className="relative grid w-full cursor-pointer justify-items-center gap-ui-1 rounded-ui-md border-0 bg-transparent p-ui-1 text-center text-foreground hover:bg-accent/50 focus-visible:outline-2 focus-visible:outline-ring"
              onClick={() => { select(active ? null : trip.id); if (!active) onSelect() }}>
              <TravelCover src={photo} className={cn('size-16 rounded-full border-3 border-solid border-card ring-2 ring-border', current && 'ring-(--soco-orange)', active && 'ring-primary')} />
              <span className={'line-clamp-2 text-ui-label font-semibold wrap-anywhere' + (active ? ' text-primary' : '')}>{trip.destination}</span>
              <span className="text-ui-caption text-muted-foreground">{current ? t('profile.travelOngoingTrip') : (planned ? t('profile.travelPlanned') + ' · ' : '') + formatUiDate(trip.startDate + 'T00:00:00Z', locale, { month: 'numeric', year: 'numeric', timeZone: 'UTC' })}</span>
            </button>
          </li>
        })}
      </ol>
    </section>}
  </div>
}

export function ProfileJourneyFilter({ journey, empty }: { journey: ProfileJourneyState; empty: boolean }) {
  const t = useUiTranslation()
  const place = journey.selected?.destination
  return <div role="status">{place && <div className="flex min-w-0 flex-wrap items-center justify-between gap-ui-2 bg-accent px-ui-3 py-ui-1 text-ui-body font-semibold text-foreground">
    <span className="min-w-0 wrap-anywhere">{t(empty ? 'profile.journeyFilterEmpty' : 'profile.journeyFilter', { place })}</span>
    <Button variant="ghost" size="lg" className="px-ui-2 text-primary" onClick={() => journey.select(null)}>{t('profile.journeyShowAll')}</Button>
  </div>}</div>
}
