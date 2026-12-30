import { useState, type ComponentProps } from 'react'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogTitle } from '@/shared/ui/dialog'
import { ChevronRight, Images, MapPinned, CalendarDays } from 'lucide-react'
import { useUiTranslation, useUiLocale, formatUiNumber } from '@/shared/i18n/locale'
import type { ProfileRequest } from '../api/profile'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import { useTravelAnnual } from '../hooks/useTravelInsights'
import { useTravelAlbum } from '../hooks/useTravelAlbum'
import { checkInEntries } from '../utils/travelEntries'
import ProfileTravelCollection from './ProfileTravelCollection'
import ProfileTravelRegions from './ProfileTravelRegions'
import ProfileTravelPlaces from './ProfileTravelPlaces'
import { AddTravelMemory } from './TravelMemoryDialog'
import ProfileJourneyHeader from './ProfileJourneyHeader'
import JourneyNotes from './JourneyNotes'
import JourneyHighlights from './JourneyHighlights'
import { JourneyMedals, JourneyFootprint, JourneyRecent, JourneyPhotos } from './JourneyShowcase'
import TravelCollections from './TravelCollections'

const tiles = [
  ['places', 'profile.travelPlaces', MapPinned],
  ['collections', 'profile.travelCollections', Images],
  ['year', 'profile.travelYear', CalendarDays],
] as const
type Panel = (typeof tiles)[number][0] | 'journal' | 'trips' | 'memories' | 'map'
type Feed = ComponentProps<typeof ProfileTravelPlaces>
type Props = {
  passport: TravelPassportState
  request?: ProfileRequest
  username: string
  feed?: Feed
} & ({ owner: true; sessionKey?: string } | { owner: false; ready: boolean })
const noRequest: ProfileRequest = async () => {
  throw Error('No profile session')
}

function scopedPassport(passport: TravelPassportState, publicView: boolean): TravelPassportState {
  const data = passport.data
  if (!publicView || !data) return passport
  const details = data.visibility === 'details',
    counts = data.visibility !== 'private'
  return {
    ...passport,
    data: {
      ...data,
      isOwner: false,
      provincesVisited: counts ? data.provincesVisited : null,
      countriesCount: counts ? data.countriesCount : null,
      tripsCount: counts ? data.tripsCount : null,
      tripsThisMonth: counts ? data.tripsThisMonth : null,
      provincesTotal: details ? data.provincesTotal : null,
      provinces: details ? data.provinces : null,
      countries: details ? data.countries : null,
      currentTrip: null,
      trips: details ? (data.trips?.filter((trip) => trip.shared) ?? null) : null,
      badges: details ? data.badges : null,
      badgeLevels: details ? (data.badgeLevels?.filter((badge) => badge.level > 0) ?? null) : null,
    },
  }
}
export default function ProfileJourney(props: Props) {
  const [preview, setPreview] = useState(false)
  return (
    <div className="grid min-w-0 gap-4 rounded-ui-lg border border-border-subtle bg-card p-3 text-foreground sm:p-4">
      <ProfileJourneyHeader
        username={props.username}
        passport={props.passport}
        request={props.request}
        sessionKey={props.owner ? props.sessionKey : undefined}
        preview={preview}
        onPreview={props.owner ? setPreview : undefined}
      />
      <JourneyContent key={preview ? 'preview' : 'profile'} {...props} preview={preview} />
    </div>
  )
}

function JourneyContent(props: Props & { preview: boolean }) {
  const { request, username, feed } = props
  const t = useUiTranslation(),
    locale = useUiLocale()
  const publicView = !props.owner || !!props.preview
  const ready = props.owner || props.ready
  const session = props.owner && !publicView ? props.sessionKey || '' : ''
  const passport = scopedPassport(props.passport, publicView)
  const { data } = passport
  const details = !publicView || data?.visibility === 'details'
  const [panel, setPanel] = useState<Panel>()
  const [entry, setEntry] = useState<string>()
  const [trip, setTrip] = useState<string>()
  const album = useTravelAlbum(request ?? noRequest, username, session)
  const annual = useTravelAnnual(request ?? noRequest, session, !!session && panel === 'year')
  const posts = ready && details ? (feed?.posts ?? []) : []
  const entries = checkInEntries(posts, publicView)
  const media = [
    ...(!publicView ? album.items.map((a) => a.item) : []),
    ...entries.flatMap((e) => e.media.flatMap((item) => (item.url ? [{ ...item, url: item.url }] : []))),
  ]
  const addMemory = !publicView && album.enabled && (
    <AddTravelMemory
      disabled={album.loading}
      deviceOnly={album.unavailable}
      places={[
        ...new Set([
          ...album.items.map((a) => a.label),
          ...entries.map((e) => e.label),
          ...(passport.catalog?.provinces.map((p) => p.name) ?? []),
        ]),
      ].filter(Boolean)}
      save={async (files, place, deviceOnly) => {
        await (deviceOnly ? album.saveDevice : album.save)(files, place)
      }}
    />
  )
  const routes = data?.trips ?? []
  const years = [
    ...new Set([...entries.map((e) => e.date.slice(0, 4)), ...routes.map((r) => r.startDate.slice(0, 4))]),
  ]
    .sort()
    .reverse()
  function openJournal(id?: string) {
    setEntry(id)
    setPanel('journal')
  }
  const selectedTrip = routes.find((r) => r.id === trip)
  const labels = {
    places: 'profile.travelPlaces',
    collections: 'profile.travelCollections',
    year: 'profile.travelYear',
    map: 'profile.footprint',
    journal: 'profile.travelJournal',
    memories: 'profile.travelMemories',
    trips: 'profile.travelTrips',
  } as const
  const hasSide = !!data && (!publicView || data.visibility !== 'private')
  const mapPanel = <ProfileTravelRegions passport={passport} />
  const enabled = !!request && ready
  return (
    <section aria-label={t('profile.travelJourney')} className="@container w-full min-w-0 text-foreground">
      <div
        className={
          'grid min-w-0 items-start gap-5 ' +
          (hasSide
            ? '@preview-grid:grid-cols-[minmax(288px,31%)_minmax(0,1fr)] @preview-grid:gap-8 @min-[1040px]:gap-10'
            : '')
        }
      >
        {hasSide && (
          <div className="contents @preview-grid:grid @preview-grid:overflow-hidden @preview-grid:rounded-ui-xl @preview-grid:border @preview-grid:border-border-subtle @preview-grid:bg-card">
            <JourneyFootprint data={data} open={() => setPanel('map')} />
            <JourneyMedals data={data} />
            <JourneyRecent
              data={data}
              publicView={publicView}
              open={(id) => {
                setTrip(id)
                setPanel('trips')
              }}
              photo={(destination) =>
                entries
                  .find((e) => e.label.toLowerCase().includes(destination.toLowerCase()))
                  ?.media.find((m) => m.kind === 'image')?.url
              }
            />
          </div>
        )}
        <div className="contents min-w-0 @preview-grid:grid @preview-grid:gap-6">
          {passport.error && (
            <Button className="order-1" variant="outline" onClick={passport.retry}>
              {t('common.retry')}
            </Button>
          )}
          {enabled ? (
            <div className="order-2 min-w-0 empty:hidden">
              <JourneyNotes
                username={username}
                request={request}
                readOnly={publicView}
                compact
                showcase
                onShow={openJournal}
              />
            </div>
          ) : (
            <p role="status">{t(ready ? 'profile.travelUnavailable' : 'common.loading')}</p>
          )}
          {!media.length && addMemory && (
            <section className="order-3 flex flex-wrap items-center justify-between gap-2 rounded-ui-lg border border-dashed border-border p-4">
              <h2 className="m-0 text-lg font-bold">{t('profile.travelMemories')}</h2>
              {addMemory}
            </section>
          )}
          <JourneyPhotos
            items={media}
            more={!!feed?.more || (!publicView && !!album.more)}
            open={() => setPanel('memories')}
          />
          <div className="order-5 flex min-w-0 gap-2 @preview-grid:gap-3">
            {tiles.map(([key, label, Icon]) => {
              if (key === 'year' && publicView && !years.length) return null
              const sub =
                key === 'places'
                  ? entries.length
                    ? formatUiNumber(entries.length, locale) + ' ' + t('profile.travelCheckIn')
                    : undefined
                  : key === 'year'
                    ? 'Beta'
                    : undefined
              return (
                <button
                  key={key}
                  type="button"
                  disabled={key === 'year'}
                  onClick={() => setPanel(key)}
                  className="disabled:pointer-events-none disabled:opacity-55 flex min-w-0 flex-1 cursor-pointer flex-col items-center justify-center gap-1 rounded-ui-lg border-0 bg-muted px-1 py-3 text-center text-ui-caption text-foreground hover:bg-accent hover:text-primary @min-[940px]:flex-row @min-[940px]:justify-start @min-[940px]:gap-2.5 @min-[940px]:px-4 @min-[940px]:py-4 @min-[940px]:text-start @min-[940px]:text-ui-label"
                >
                  <Icon className="shrink-0 text-primary" size={21} />
                  <span className="grid min-w-0 gap-0.5">
                    <strong className="font-semibold wrap-anywhere">{t(label)}</strong>
                    {sub && (
                      <small className="hidden text-ui-caption text-muted-foreground @min-[940px]:block">
                        {sub}
                      </small>
                    )}
                  </span>
                  <ChevronRight
                    className="ms-auto hidden shrink-0 text-muted-foreground @min-[940px]:block"
                    size={16}
                  />
                </button>
              )
            })}
          </div>
        </div>
      </div>
      <Dialog
        open={!!panel}
        onOpenChange={(open) => {
          if (!open) setPanel(undefined)
        }}
      >
        {panel && (
          <DialogContent
            aria-describedby={undefined}
            className="max-h-[92dvh] w-[96vw] max-w-4xl overflow-y-auto px-4 pt-12 pb-4 sm:px-6 sm:pb-6"
          >
            <DialogTitle
              className={
                panel === 'places' || panel === 'trips' || (panel === 'year' && publicView)
                  ? 'pe-8'
                  : 'sr-only'
              }
            >
              {t(labels[panel])}
            </DialogTitle>
            {panel === 'map' && mapPanel}
            {panel === 'places' && (
              <>
                {mapPanel}
                {details && feed && <ProfileTravelPlaces {...feed} publicOnly={publicView} />}
              </>
            )}
            {panel === 'collections' && enabled && (
              <TravelCollections request={request} username={username} readOnly={publicView} />
            )}
            {panel === 'journal' && enabled && (
              <JourneyNotes request={request} username={username} initialId={entry} readOnly={publicView} />
            )}
            {panel === 'memories' && feed && (
              <ProfileTravelPlaces
                {...feed}
                gallery
                action={addMemory}
                localAlbum={publicView ? undefined : album}
                publicOnly={publicView}
              />
            )}
            {panel === 'trips' && selectedTrip && (
              <ProfileTravelCollection passport={passport} kind="trips" list tripsOverride={[selectedTrip]} />
            )}
            {panel === 'year' && publicView && (
              <div className="grid gap-4">
                <small>{t('profile.journeyVisibleYear')}</small>
                {years.map((year) => (
                  <div key={year} className="grid gap-2 rounded-ui-lg bg-accent p-5">
                    <strong className="text-2xl">{year}</strong>
                    <div>
                      {t('profile.travelTrips')} ·{' '}
                      {formatUiNumber(routes.filter((r) => r.startDate.startsWith(year)).length, locale)}
                    </div>
                    <div>
                      {t('profile.travelCheckIn')} ·{' '}
                      {formatUiNumber(entries.filter((e) => e.date.startsWith(year)).length, locale)}
                    </div>
                  </div>
                ))}
              </div>
            )}
            {panel === 'year' && !publicView && feed && (
              <JourneyHighlights
                {...feed}
                passport={passport}
                annual
                annualData={annual}
                go={(next) => {
                  if (next === 'trips') setTrip(routes[0]?.id)
                  setPanel(next)
                }}
              />
            )}
          </DialogContent>
        )}
      </Dialog>
    </section>
  )
}
