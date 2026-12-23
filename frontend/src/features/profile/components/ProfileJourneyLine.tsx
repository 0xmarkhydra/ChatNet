import { lazy, Suspense, useEffect, useRef, useState, type ReactNode } from 'react'
import { Check, MapPin, MessageCircle, Plus, Route } from 'lucide-react'
import { formatUiDate, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { cn } from '@/shared/lib/utils'
import { Button } from '@/shared/ui/button'
import type { ProfileJourneyState } from '../hooks/useProfileJourney'
import type { TravelSocialState } from '../hooks/useTravelSocial'
import ProfileCurrentTrip from './ProfileCurrentTrip'
import ProfileJoinRequest from './ProfileJoinRequest'
import { NEXT_POLL_ID } from './ProfileNextPoll'
import type { ProvinceComparison } from './ProfileProvinceMap'
import TravelCover from './TravelCover'

const ProfileProvinceMap = lazy(() => import('./ProfileProvinceMap'))

type Props = {
  journey: ProfileJourneyState
  owner?: boolean
  /** Mobile starts at the newest trip; desktop reads left to right and ends at the newest. */
  newestFirst?: boolean
  className?: string
  /** Visitor view only: how the two passports compare. */
  comparison?: ProvinceComparison & { name: string; catalog: { code: string; name: string }[] }
  social?: TravelSocialState
  onOpenTravel: () => void
  onSelect: () => void
  onCheckIn?: () => void
  onAskJoin?: () => void
}

const stopClass = 'relative max-w-52 min-w-26 flex-1 before:absolute before:top-11 before:left-1/2 before:w-full before:border-0 before:border-t-2 before:border-dashed before:border-primary/30 last:before:hidden'
const stopButtonClass = 'relative grid w-full cursor-pointer justify-items-center gap-ui-1 rounded-ui-md border-0 bg-transparent px-ui-1 pt-1.5 pb-ui-1 text-center text-foreground focus-visible:outline-2 focus-visible:outline-ring'

function StopLabel({ name, note, className = 'text-muted-foreground', active }: { name: string; note: ReactNode; className?: string; active?: boolean }) {
  return <>
    <span className={'mt-1.5 line-clamp-2 text-ui-body font-semibold wrap-anywhere' + (active ? ' text-primary' : '')}>{name}</span>
    <span className={'text-ui-caption ' + className}>{note}</span>
  </>
}

export default function ProfileJourneyLine({ journey, owner = false, newestFirst = false, className, comparison, social, onOpenTravel, onSelect, onCheckIn, onAskJoin }: Props) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const list = useRef<HTMLOListElement>(null)
  const { stops, selected, select, currentTrip, ready } = journey
  const [mapOpen, setMapOpen] = useState(false)
  const shared = comparison?.theirs.filter(code => comparison.mine.includes(code)) ?? []
  const sharedNames = comparison?.catalog.filter(province => shared.includes(province.code)).map(province => province.name) ?? []
  const poll = social?.data?.poll
  const draft = poll?.options.find(option => option.id === poll.draft)
  const join = social?.data?.join
  const canJoin = Boolean(!owner && currentTrip?.lookingForCompanion && (social?.data || onAskJoin))
  const showLine = stops.length > 0 || (owner && ready)
  useEffect(() => {
    if (!newestFirst && list.current) list.current.scrollLeft = list.current.scrollWidth
  }, [newestFirst, stops.length])
  if (!showLine && !shared.length && !(owner && social?.data?.joinRequests.length)) return null
  const next = owner && <li key="next" className={stopClass}>
    <button type="button" className={stopButtonClass} onClick={() => {
      const target = document.getElementById(NEXT_POLL_ID)
      if (target) target.scrollIntoView({ block: 'center' })
      else onOpenTravel()
    }}>
      <span className={'grid size-19 place-items-center rounded-full border-2 text-primary ' + (draft ? 'border-solid border-primary bg-accent' : 'border-dashed border-primary/60 bg-card')}>
        {draft ? <Check size={22} aria-hidden="true" /> : <Plus size={22} aria-hidden="true" />}
      </span>
      {draft ? <StopLabel name={draft.place} note={t('profile.pollDraft')} className="font-semibold text-primary" />
        : <StopLabel name={t('profile.journeyNext')} note={t(poll ? 'profile.pollOngoing' : 'profile.journeyPlan')} />}
    </button>
  </li>
  const items = stops.map(({ trip, planned, current, photo }) => {
    const active = selected?.id === trip.id
    return <li key={trip.id} className={stopClass}>
      <button type="button" aria-pressed={active} title={trip.title} className={stopButtonClass}
        onClick={() => { select(active ? null : trip.id); if (!active) onSelect() }}>
        <TravelCover src={photo} className={cn('size-19 rounded-full border-4 border-solid border-card ring-2 ring-primary/25', current && 'ring-3 ring-(--soco-orange)', active && 'ring-4 ring-primary')} />
        <StopLabel name={trip.destination} active={active} className={current ? 'font-semibold text-warning' : undefined}
          note={current ? t('profile.journeyHere') : (planned ? t('profile.travelPlanned') + ' · ' : '') + formatUiDate(trip.startDate + 'T00:00:00Z', locale, { month: 'numeric', year: 'numeric', timeZone: 'UTC' })} />
      </button>
    </li>
  })
  return <div data-slot="profile-journey" className={cn('grid min-w-0 gap-ui-3 bg-card pb-ui-3', className)}>
    {currentTrip && <ProfileCurrentTrip trip={currentTrip} photo={stops.find(stop => stop.current)?.photo} actions={<>
      {onCheckIn && <Button size="lg" variant="outline" className="border-0 px-ui-4" onClick={onCheckIn}><MapPin size={18} aria-hidden="true" />{t('profile.checkinShort')}</Button>}
      {canJoin && (join === 'accepted' ? <p className="m-0 flex min-h-control-touch items-center">{t('profile.joinDone')}</p> : join
        ? <Button size="lg" variant={join === 'sent' ? 'ghost' : 'outline'} disabled={social?.busy} className={cn('h-auto min-h-control-touch border-0 px-ui-4 whitespace-normal', join === 'sent' && 'bg-white/15 text-white hover:bg-white/25')}
            onClick={() => void social?.change({ path: '/join', body: { tripId: currentTrip.id, sent: join === 'none' } })}>{join === 'sent' ? t('profile.joinSent', { name: comparison?.name ?? '' }) : t('profile.joinAsk')}</Button>
        : <Button size="lg" variant="outline" className="border-0 px-ui-4" onClick={onAskJoin}><MessageCircle size={18} aria-hidden="true" />{t('profile.journeyAskJoin')}</Button>)}
      {!canJoin && <Button size="lg" variant="ghost" className="bg-white/15 px-ui-4 text-white hover:bg-white/25" onClick={onOpenTravel}>{t('profile.journeyViewTrip')}</Button>}
    </>} />}
    {canJoin && social?.failed === '/join' && <p role="alert" className="m-0 text-ui-label text-destructive">{t('profile.socialFailed')}</p>}
    {owner && social && <ProfileJoinRequest social={social} />}
    {comparison && shared.length > 0 && <section aria-label={t('profile.compareMap', { name: comparison.name })} className="overflow-hidden rounded-ui-xl border border-solid border-border-subtle">
      <div className="flex min-h-15 min-w-0 items-center gap-ui-3 px-3.5 py-2">
        <Route size={22} aria-hidden="true" className="shrink-0 text-primary" />
        <p className="m-0 grid min-w-0 flex-1 gap-0.5 wrap-anywhere">
          <strong className="text-ui-body font-semibold text-foreground">{t('profile.journeyShared', { count: shared.length })}</strong>
          {sharedNames.length > 0 && <span className="text-ui-label text-muted-foreground">{sharedNames.join(', ')}</span>}
        </p>
        <span className="shrink-0 text-ui-body font-medium"><Button size="lg" variant="ghost" className="shrink-0 px-ui-2 text-primary" aria-expanded={mapOpen} onClick={() => setMapOpen(open => !open)}>{t(mapOpen ? 'common.collapse' : 'profile.journeyMap')}</Button></span>
      </div>
      {mapOpen && <Suspense fallback={<div role="status" className="grid h-110 place-items-center text-ui-label text-muted-foreground">{t('common.loading')}</div>}>
        <ProfileProvinceMap theirs={comparison.theirs} mine={comparison.mine} name={comparison.name} />
      </Suspense>}
    </section>}
    {showLine && <section aria-label={t('profile.travelTrips')} className="min-w-0">
      <ol ref={list} role="list" className="m-0 flex list-none overflow-x-auto overscroll-x-contain p-0 [scrollbar-width:none]">
        {newestFirst ? <>{next}{items}</> : <>{[...items].reverse()}{next}</>}
      </ol>
    </section>}
  </div>
}

export function ProfileJourneyFilter({ journey, empty }: { journey: ProfileJourneyState; empty: boolean }) {
  const t = useUiTranslation()
  const place = journey.selected?.destination
  return <div role="status">{place && <div className="m-ui-2 flex min-w-0 items-center justify-between gap-ui-3 rounded-ui-lg bg-accent py-1.5 pr-1.5 pl-ui-4 text-ui-body font-semibold text-foreground">
    <span className="min-w-0 font-medium wrap-anywhere">{t(empty ? 'profile.journeyFilterEmpty' : 'profile.journeyFilter', { place })}</span>
    <Button variant="outline" size="lg" className="border-0 px-ui-4 text-primary" onClick={() => journey.select(null)}>{t('common.seeAll')}</Button>
  </div>}</div>
}
