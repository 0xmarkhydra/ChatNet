import {PassportAtlas} from './JourneyAtlas'
import { useState, useRef } from 'react'
import {
  Compass,
  Map as MapIcon,
  Route,
  Images,
  NotebookPen,
  ArrowUpRight,
  Plane,
  BookOpen,
  MapPinPlus,
  Award,
  CalendarDays,
} from 'lucide-react'
import JourneyBadges from './JourneyBadges'
import JourneyHighlights, { journeyEvents } from './JourneyHighlights'
import JourneyOverview, { FootprintPlaces, groupFootprints } from './JourneyOverview'
import { JourneyContentSkeleton, JourneyProgress, JourneyCardsSkeleton, JourneyLoading } from './JourneyLoading'
import { useTravelAlbum } from '../hooks/useTravelAlbum'
import { AddTravelMemory } from './TravelMemoryDialog'
import { checkInEntries, matches } from '../utils/travelEntries'
import JourneyPlaces from './JourneyPlaces'
import JourneyNotes from './JourneyNotes'
import { Dialog, DialogTrigger, DialogContent, DialogTitle } from '@/shared/ui/dialog'
import { useSearchParams } from 'react-router-dom'
import { useUiTranslation, useUiLocale, formatUiDate } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { SearchField } from '@/shared/ui/search-field'
import PageHeader from '@/shared/ui/PageHeader'
import ExpandableSidebar from '@/shared/ui/ExpandableSidebar'
import UserAvatar from '@/shared/ui/UserAvatar'
import { cn } from '@/shared/lib/utils'
import { useTravelPassport } from '../hooks/useTravelPassport'
import { useTravelTripPages } from '../hooks/useTravelTripPages'
import { useTravelPrivate } from '../hooks/useTravelPrivate'
import { useTravelCheckinSearch, useTravelAnnual } from '../hooks/useTravelInsights'
import JourneyPrivateStatus from './JourneyPrivateStatus'
import { parsePostExtras, parseMapCheckIn } from '../../feed'
import type { ProfileRequest } from '../api/profile'
import type { Post } from '../../feed'
import ProfileTravelManager from './ProfileTravelManager'
import ProfileTravelRegions from './ProfileTravelRegions'
import ProfileTravelCollection from './ProfileTravelCollection'
import ProfileTravelPlaces from './ProfileTravelPlaces'
import TravelCover from './TravelCover'
import { TravelPhotoOpener } from './TravelMediaViewer'
import TravelPassportBanner from './TravelPassportBanner'
import JourneyPassportBook from './JourneyPassportBook'
import TravelAllTrips from './TravelAllTrips'
import TravelJournal from './TravelJournal'
import { uploadStagePhotos } from '../api/travelResources'
import TravelCollections from './TravelCollections'

const tabs = [
  { id: 'overview', label: 'profile.travelOverview', Icon: Compass },
  { id: 'places', label: 'profile.travelPlaces', Icon: MapIcon },
  { id: 'trips', label: 'profile.travelTrips', Icon: Route },
  { id: 'collections', label: 'profile.travelCollections', Icon: Images },
  { id: 'memories', label: 'profile.travelMemories', Icon: Images },
  { id: 'timeline', label: 'profile.travelJournal', Icon: NotebookPen },
  { id: 'badges', label: 'profile.travelBadges', Icon: Award },
  { id: 'year', label: 'profile.travelYear', Icon: CalendarDays },
  { id: 'passport', label: 'profile.travelCard', Icon: BookOpen },
] as const
type TravelTab = (typeof tabs)[number]['id']
export function travelTab(value: string | null): TravelTab {
  return tabs.find((tab) => tab.id === value)?.id ?? 'overview'
}
type Props = {
  onCheckIn: () => void
  upload?: (files:File[])=>Promise<import('@/shared/utils/media').MediaAttachment[]>
  request: ProfileRequest
  username: string
  sessionKey: string
  posts: Post[]
  busy: boolean
  error: string
  more: boolean
  onRetry: () => void
  onMore: () => void
  onOpen: (post: Post) => void
  onOpenId?: (id: number) => void
}
export default function TravelPassportPage(props: Props) {
  return <TravelPassportBody key={JSON.stringify([props.sessionKey, props.username])} {...props} />
}
function TravelPassportBody({
  request,
  username,
  sessionKey,
  posts,
  onCheckIn,
  onOpenId,
  upload,
  ...checkins
}: Props) {
  const t = useUiTranslation(),
    locale = useUiLocale()
  const [params, setParams] = useSearchParams()
  const tab = travelTab(params.get('tab'))
  const targetPlace = tab === 'places' ? params.get('place') : null
  const [journalCount, setJournalCount] = useState<number | null>(null)
  const passport = useTravelPassport({
    request,
    username,
    sessionKey,
    owner: true,
    enabled: true,
    revision: JSON.stringify(posts.map((p) => [p.id, p.visibility, p.content, p.publishLocation, p.place?.id, p.updatedAt])),
  })
  const data = passport.data,
    current = data?.currentTrip
  const featured = current ?? data?.trips?.[0]
  const date = (value: string) => formatUiDate(value, locale, { dateStyle: 'medium', timeZone: 'UTC' })
  const [noteId, setNoteId] = useState<string>()
  const [query, setQuery] = useState('')
  const tripPages = useTravelTripPages(request, username, sessionKey, tab === 'year' || tab === 'timeline' || Boolean(query.trim()), query.trim())
  const localAlbum = useTravelAlbum(request, username, sessionKey)
  const [albumRevision, setAlbumRevision] = useState(0)
  const privateData = useTravelPrivate(request, username, sessionKey)
  const searchResults = useTravelCheckinSearch(request, sessionKey, query)
  const annual = useTravelAnnual(request, sessionKey, tab === 'year' && !query.trim())
  const pane = useRef<HTMLDivElement>(null)
  const go = (next: TravelTab, place?: string) => {
    setQuery('')
    setParams((previous) => {
      const p = new URLSearchParams(previous)
      p.set('tab', next)
      if (next === 'places' && place) p.set('place', place)
      else p.delete('place')
      return p
    })
    if (pane.current) pane.current.scrollTop = 0
  }
  const entries = checkInEntries(posts)
  const footprints = groupFootprints(posts)
  const photos = entries.flatMap(entry => entry.media.flatMap(media =>
    media.kind === 'image' && media.url ? [{ ...media, url: media.url, location: entry.label, date: entry.date }] : []
  ))
  const photosFor = (destination: string, start?: string, end?: string) =>
    destination.trim() ? photos.filter(photo =>
      (!start || photo.date?.slice(0, 10) >= start.slice(0, 10)) && (!end || photo.date?.slice(0, 10) <= end.slice(0, 10)) &&
      matches(photo.location, destination)
    ) : []
  const tripPhotos = featured ? photosFor(featured.destination, featured.startDate, featured.endDate) : []
  const tripPhoto = tripPhotos[0]?.url
  const coverFor = (destination: string, start?: string, end?: string) => photosFor(destination, start, end)[0]?.url
  const trips = tripPages.trips
  const heading = t(tabs.find((v) => v.id === tab)!.label)
  const ownHeading = !query.trim() && (tab === 'collections' ||
    (data && ['timeline', 'trips', 'year', 'memories', 'badges'].includes(tab)))
  return (
    <main className="@container flex min-h-0 min-w-0 flex-1 flex-col bg-background text-foreground">
      <PageHeader
        layout="centered"
        title={t('profile.travelJourney')}
        search={
          <SearchField
            aria-label={t('profile.travelSearch')}
            placeholder={t('profile.travelSearch')}
            value={query}
            onValueChange={setQuery}
          />
        }
        actions={
          <>
            <Button
              variant="ghost"
              size="lg"
              className="px-2 sm:px-3"
              aria-label={t('profile.travelCard')}
              onClick={() => go('passport')}
            >
              <BookOpen aria-hidden="true" />
              <span className="hidden sm:inline">{t('profile.travelCard')}</span>
            </Button>
            <Button size="lg" className="px-3 sm:px-4" onClick={onCheckIn}>
              <MapPinPlus aria-hidden="true" />
              {t('profile.travelCheckIn')}
            </Button>
          </>
        }
      />
      <div ref={pane} className="min-h-0 flex-1 overflow-y-auto overscroll-y-contain [scrollbar-gutter:stable]">
        <div className="mx-auto grid w-full max-w-355 @container grid-cols-1 items-start gap-3 px-3 pt-3 pb-24 sm:px-5">
          <div className="grid min-w-0 items-start gap-3 @journey-desktop:grid-cols-[250px_minmax(0,1fr)] @journey-desktop:gap-4">
          <nav
            aria-label={t('profile.travelJourney')}
            className="flex min-w-0 gap-1 overflow-x-auto rounded-ui-xl border border-solid border-border-subtle bg-card p-1.5 [scrollbar-width:none] @journey-desktop:hidden"
          >
            {tabs
              .filter((v) => v.id !== 'passport')
              .map(({ id, label, Icon }) => (
                <Button
                  key={id}
                  variant="ghost"
                  aria-current={tab === id && !query.trim() ? 'page' : undefined}
                  className={cn(
                    'shrink-0 gap-2 px-3 lg:grow',
                    tab === id && !query && 'bg-primary/10 font-semibold text-primary',
                  )}
                  onClick={() => go(id)}
                >
                  <Icon size={18} />
                  {t(label)}
                </Button>
              ))}
          </nav>
          <div className="relative hidden w-sidebar-expanded @journey-desktop:sticky @journey-desktop:top-3 @journey-desktop:z-20 @journey-desktop:block">
            <ExpandableSidebar collapsible={false} label={t('profile.travelJourney')} navLabel={t('profile.travelJourney')}
              className="relative inset-auto z-20 before:rounded-ui-lg before:border before:border-border-subtle"
              header={<div className="mb-3 flex min-w-0 items-center gap-3 border-0 border-b border-solid border-border-subtle px-2 pb-4"><UserAvatar name={username} username={username} size="lg" storyStatus="none"/><div className="min-w-0"><strong className="block text-ui-section">{t('profile.travelJourney')}</strong><span className="block truncate text-ui-caption text-muted-foreground">@{username}</span></div></div>}
              footer={<JourneyProgress data={data ?? null} loading={passport.busy && !data} />}
              items={tabs.filter(v => v.id !== 'passport').map(({id, label, Icon}) => ({key: id, label: t(label), Icon, active: tab === id && !query.trim(), action: () => go(id)}))} />
          </div>
          <div className="@container grid min-w-0 grid-cols-1 gap-4">
            {ownHeading ? null : tab === 'overview' && !query.trim() ? (
              <div className="flex flex-wrap items-center justify-between gap-2">
                <h2 className="m-0 text-ui-display! font-bold">{heading}</h2>
                <Button variant="ghost" className="text-primary" onClick={() => go('year')}>
                  <CalendarDays />{t('profile.travelYear')}
                </Button>
              </div>
            ) : (
            <h2 className="m-0 text-ui-display! font-bold">
              {query.trim() ? t('profile.travelSearch') : heading}
            </h2>
            )}
            {tab === 'collections' && !query.trim() ? (
              <TravelCollections key={sessionKey + ':' + username} request={request} username={username} />
            ) : passport.busy && !data ? (
              <JourneyContentSkeleton tab={tab} />
            ) : passport.error && !data ? (
              <div role="status" className="grid justify-items-start gap-3 rounded-ui-lg bg-card p-5">
                <p>{t('profile.travelUnavailable')}</p>
                <Button onClick={passport.retry}>{t('common.retry')}</Button>
              </div>
            ) : !data ? (
              <p>{t('profile.travelUnavailable')}</p>
            ) : (
              <>
                <JourneyPrivateStatus data={privateData} />
                {query.trim() ? (
                  <>
                    <JourneyPlaces request={request} onOpenId={onOpenId} photosFor={photosFor}
                      key="search"
                      passport={passport}
                      privateData={privateData}
                      search={query}
                      onCheckIn={onCheckIn}
                    />
                    {trips.length > 0 && (
                      <ProfileTravelCollection
                        passport={passport}
                        kind="trips"
                        tripsOverride={trips}
                        onTrip={() => go('trips')}
                      />
                    )}
                    {(tripPages.busy || tripPages.error || tripPages.cursor) && <Button variant="outline" disabled={tripPages.busy} onClick={tripPages.error && !tripPages.cursor ? tripPages.retry : () => void tripPages.more()}>{t(tripPages.busy ? 'common.loading' : tripPages.error ? 'common.retry' : 'profile.loadMoreTrips')}</Button>}
                    {(searchResults.busy || searchResults.error || searchResults.cursor) && <Button variant="outline" disabled={searchResults.busy} onClick={searchResults.error && !searchResults.cursor ? searchResults.retry : () => void searchResults.more()}>{t(searchResults.busy ? 'common.loading' : searchResults.error ? 'common.retry' : 'profile.loadOlderPosts')}</Button>}
                    {searchResults.items.map(item => {
                      const location = parsePostExtras(item.content).location
                      const label = parseMapCheckIn(location)?.name || location
                      return (
                      <Button
                        key={item.postId}
                        variant="outline"
                        className="min-w-0 justify-start"
                        disabled={!onOpenId && !posts.some(post => post.id === item.postId)}
                        onClick={() => {
                          if (onOpenId) onOpenId(item.postId)
                          else {
                            const post = posts.find(p => p.id === item.postId)
                            if (post) checkins.onOpen(post)
                          }
                        }}
                      >
                        <Images />
                        <span className="truncate">
                          {label} · {date(item.createdAt)}
                        </span>
                      </Button>
                      )
                    })}
                  </>
                ) : (
                  <>
                    {tab === 'overview' && (
                      <>
                        <div className="grid min-w-0 gap-4.5 @min-[760px]:grid-cols-[minmax(0,1.92fr)_minmax(272px,1fr)]">
                          <JourneyOverview places={footprints} journalCount={journalCount} localCount={localAlbum.items.length}
                            mapAction={
                              <Dialog>
                                <DialogTrigger asChild>
                                  <Button
                                    variant="ghost"
                                    className="rounded-ui-lg border border-solid border-white/35 bg-black/35 text-white backdrop-blur-md hover:bg-black/60 hover:text-white"
                                  >
                                    <MapIcon />
                                    {t('profile.previewMap')}
                                  </Button>
                                </DialogTrigger>
                                <DialogContent className="max-w-275" aria-describedby={undefined}>
                                  <DialogTitle>{t('profile.footprint')}</DialogTitle>
                                  <PassportAtlas passport={passport} onOpen={(name) => { go('places'); setQuery(name) }} />
                                </DialogContent>
                              </Dialog>
                            }
                            passport={passport}
                            posts={posts}
                            {...checkins}
                            go={go}
                          />
                          <div className="grid min-w-0 grid-rows-[1fr_auto] gap-4.5">
                            <section className="flex min-w-0 flex-col gap-2.5 overflow-hidden rounded-ui-xl border border-solid border-border-subtle bg-card p-4.5">
                              <div className="flex items-center justify-between gap-2">
                                <h2 className="m-0 text-ui-section font-bold">
                                  {t(current ? 'profile.travelCurrentTrip' : 'profile.featuredTrips')}
                                </h2>
                                <Button
                                  size="sm"
                                  variant="ghost"
                                  className="text-primary"
                                  onClick={() => go('trips')}
                                >
                                  {t('profile.travelFilterAll')}
                                  <ArrowUpRight />
                                </Button>
                              </div>
                              <div className="relative flex min-w-0 flex-1 flex-col">
                              <button
                                type="button"
                                onClick={() => go('trips')}
                                className="group flex min-w-0 flex-1 cursor-pointer flex-col gap-3 border-0 bg-transparent p-0 text-start text-foreground"
                              >
                                <div className="relative min-h-50 w-full @min-[760px]:min-h-32 flex-1 overflow-hidden rounded-ui-lg bg-accent">
                                  {tripPhoto ? (
                                    <img
                                      src={tripPhoto}
                                      alt=""
                                      className="absolute inset-0 size-full object-cover"
                                    />
                                  ) : (
                                    <TravelCover
                                      destination={featured?.destination ?? 'Đà Lạt'}
                                      className="absolute inset-0 size-full object-cover"
                                    />
                                  )}
                                  {!featured && (
                                    <span className="absolute inset-0 grid place-items-center bg-linear-to-t from-black/40 to-transparent">
                                      <span className="grid size-14 place-items-center rounded-full border border-solid border-white/40 bg-black/20 text-white backdrop-blur-sm">
                                        <Plane size={26} />
                                      </span>
                                    </span>
                                  )}
                                </div>
                                <div className="flex w-full items-center justify-between gap-2">
                                  <div className="min-w-0">
                                    <strong className="block truncate text-ui-section">
                                      {featured?.title ?? t('profile.noTrips')}
                                    </strong>
                                    <span
                                      className={
                                        featured
                                          ? 'text-ui-caption text-muted-foreground'
                                          : 'text-ui-label text-primary'
                                      }
                                    >
                                      {featured
                                        ? date(featured.startDate) + ' – ' + date(featured.endDate)
                                        : t('profile.manageTrips')}
                                    </span>
                                  </div>
                                  <ArrowUpRight className="shrink-0 text-primary" size={18} />
                                </div>
                              </button>
                              <TravelPhotoOpener items={tripPhotos} className="absolute end-2 top-2 z-20" />
                              </div>
                            </section>
                            <JourneyBadges data={data} open={() => go('badges')} />
                          </div>
                        </div>
                        <div className="grid min-w-0 gap-4.5 @min-[760px]:grid-cols-[minmax(0,1.92fr)_minmax(272px,1fr)]">
                          <ProfileTravelPlaces
                            posts={posts}
                            {...checkins}
                            showMap={false}
                            gallery
                            localAlbum={localAlbum}
                            compact
                            action={
                              <Button variant="ghost" className="text-primary" onClick={() => go('memories')}>
                                {t('profile.travelViewAll')}
                                <ArrowUpRight />
                              </Button>
                            }
                          />
                          <JourneyNotes key={privateData.importRevision} request={request} username={username} compact onCount={setJournalCount} onShow={id => { setNoteId(id); go('timeline') }} />
                        </div>
                      </>
                    )}
                    {tab === 'places' && (
                      <>
                        {checkins.busy && !footprints.length ? <JourneyLoading><JourneyCardsSkeleton kind="places"/></JourneyLoading> : <FootprintPlaces places={footprints} target={targetPlace} onOpen={checkins.onOpen} more={checkins.more} />}
                        <JourneyPlaces request={request} onOpenId={onOpenId} photosFor={photosFor} passport={passport} privateData={privateData} search="" onCheckIn={onCheckIn} />
                      </>
                    )}
                    {tab === 'year' && (
                      <JourneyHighlights annual photosFor={photosFor} passport={passport} posts={posts} {...checkins} go={go} tripPages={tripPages} annualData={annual} />
                    )}
                    {tab === 'badges' && <JourneyBadges data={data} />}
                    {tab === 'passport' && (
                      <>
                        <TravelPassportBanner
                          username={username}
                          action={
                            <ProfileTravelManager sessionKey={sessionKey} request={request} username={username} passport={passport} />
                          }
                        />
                        <JourneyPassportBook passport={passport} username={username} onCheckIn={onCheckIn} onPlaces={() => go('places')} />
                        <ProfileTravelCollection passport={passport} kind="badges" />
                        <details className="min-w-0 rounded-ui-xl border border-solid border-border-subtle bg-card p-4">
                          <summary className="cursor-pointer text-ui-section font-semibold text-primary">{t('profile.footprint')}</summary>
                          <ProfileTravelRegions passport={passport} layout="places" />
                        </details>
                      </>
                    )}
                    {tab === 'trips' && (
                      <TravelAllTrips photosFor={photosFor} key={sessionKey + ':' + username} request={request} username={username} sessionKey={sessionKey} passport={passport} upload={upload??(files=>uploadStagePhotos(request,files))} />
                    )}
                    {tab === 'memories' && (
                      <ProfileTravelPlaces key={albumRevision} posts={posts} {...checkins} showMap={false} gallery localAlbum={localAlbum}
                        action={localAlbum.enabled && <AddTravelMemory disabled={localAlbum.loading} deviceOnly={localAlbum.unavailable}
                          places={[...new Set([
                            ...localAlbum.items.map(item=>item.label),
                            ...entries.map(entry=>entry.label),
                            ...journeyEvents(passport,locale).map(event=>event.label),
                            ...(passport.catalog?.provinces.map(p=>p.name)??[]),
                          ])].filter(Boolean)}
                          save={async (files,place,deviceOnly)=>{await (deviceOnly ? localAlbum.saveDevice : localAlbum.save)(files,place);setAlbumRevision(value=>value+1)}}
                        />} />
                    )}
                    {tab === 'timeline' && (
                      <>
                        <JourneyNotes key={privateData.importRevision} request={request} username={username} initialId={noteId} />
                        <details className="min-w-0">
                          <summary className="cursor-pointer py-3 text-ui-section font-semibold text-primary">{t('profile.timeline')}</summary>
                        <TravelJournal passport={passport} posts={posts} trips={tripPages.trips} onOpen={checkins.onOpen} />
                        {(tripPages.busy || tripPages.error || tripPages.cursor) && <Button variant="outline" disabled={tripPages.busy} onClick={tripPages.error && !tripPages.cursor ? tripPages.retry : () => void tripPages.more()}>{t(tripPages.busy ? 'common.loading' : tripPages.error ? 'common.retry' : 'profile.loadMoreTrips')}</Button>}
                        {(checkins.error || checkins.more) && <Button variant="outline" disabled={checkins.busy} onClick={checkins.error ? checkins.onRetry : checkins.onMore}>{t(checkins.error ? 'common.retry' : 'profile.loadOlderPosts')}</Button>}
                        </details>
                      </>
                    )}
                  </>
                )}
              </>
            )}
          </div>
          </div>
        </div>
      </div>
    </main>
  )
}
