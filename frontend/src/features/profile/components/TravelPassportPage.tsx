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
  Bookmark,
} from 'lucide-react'
import JourneyBadges from './JourneyBadges'
import { earnedTravelBadges } from '../utils/travelBadgeLevels'
import JourneyHighlights, { journeyEvents } from './JourneyHighlights'
import { FootprintPlaces, groupFootprints } from './JourneyOverview'
import JourneyDashboard from './JourneyDashboard'
import { JourneyContentSkeleton, JourneyCardsSkeleton, JourneyLoading } from './JourneyLoading'
import { useTravelAlbum } from '../hooks/useTravelAlbum'
import { AddTravelMemory } from './TravelMemoryDialog'
import { checkInEntries, matches } from '../utils/travelEntries'
import JourneyPlaces from './JourneyPlaces'
import JourneyNotes from './JourneyNotes'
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
import ProfileTravelCollection, { badgeStyles } from './ProfileTravelCollection'
import ProfileTravelPlaces from './ProfileTravelPlaces'
import { TravelPhotoOpener } from './TravelMediaViewer'
import TravelPassportBanner from './TravelPassportBanner'
import JourneyPassportBook from './JourneyPassportBook'
import TravelAllTrips from './TravelAllTrips'
import { TripInvitations } from './TripInvitations'
import TravelJournal from './TravelJournal'
import { readCollections, readNotes } from '../api/travelResources'
import { useTravelResources } from '../hooks/useTravelResources'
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
// Year in review is still beta: listed in the menu, not openable.
const isLocked = (id: TravelTab) => id === 'year'
export function travelTab(value: string | null): TravelTab {
  return tabs.find((tab) => tab.id === value && !isLocked(tab.id))?.id ?? 'overview'
}
type Props = {
  onCheckIn: () => void
  request: ProfileRequest
  username: string
  displayName?: string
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
  displayName = username,
  ...checkins
}: Props) {
  const t = useUiTranslation(),
    locale = useUiLocale()
  const [params, setParams] = useSearchParams()
  const tab = travelTab(params.get('tab'))
  const targetPlace = tab === 'places' ? params.get('place') : null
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
  const [tripTarget, setTripTarget] = useState<{ id: string; day?: string }>()
  const [query, setQuery] = useState('')
  const tripPages = useTravelTripPages(request, username, sessionKey, true, query.trim())
  const localAlbum = useTravelAlbum(request, username, sessionKey)
  const [albumRevision, setAlbumRevision] = useState(0)
  const privateData = useTravelPrivate(request, username, sessionKey)
  const albums = useTravelResources((signal, after) => readCollections(request, username, signal, after), undefined, 'resources', { username, key: 'album-count' })
  const notes = useTravelResources((signal, after) => readNotes(request, username, signal, after), undefined, 'journal', { username, key: 'journal-notes' })
  const searchResults = useTravelCheckinSearch(request, sessionKey, query)
  const annual = useTravelAnnual(request, sessionKey, tab === 'year' && !query.trim())
  const pane = useRef<HTMLDivElement>(null)
  const go = (next: TravelTab, place?: string) => {
    setQuery('')
    setTripTarget(undefined)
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
  const memoryAction = localAlbum.enabled && <AddTravelMemory outline={tab === 'overview'} disabled={localAlbum.loading} deviceOnly={localAlbum.unavailable}
      places={[...new Set([
        ...localAlbum.items.map(item=>item.label),
        ...entries.map(entry=>entry.label),
        ...journeyEvents(passport,locale).map(event=>event.label),
        ...(passport.catalog?.provinces.map(p=>p.name)??[]),
      ])].filter(Boolean)}
      save={async (files,place,deviceOnly)=>{await (deviceOnly ? localAlbum.saveDevice : localAlbum.save)(files,place);setAlbumRevision(value=>value+1)}}
    />
  // A count is shown only once its whole list is known.
  const mediaCount = entries.reduce((total, entry) => total + entry.media.length, localAlbum.items.length)
  const allMedia = !checkins.more && !checkins.busy && !checkins.error && !localAlbum.more && !localAlbum.loading && !localAlbum.error
  const complete = (list: typeof albums | typeof notes) => !list.loading && !list.error && !list.cursor
  const counts: Partial<Record<TravelTab, number>> = {
    places: data ? journeyEvents(passport, locale).length : undefined,
    trips: query.trim() || tripPages.busy || tripPages.error || tripPages.cursor ? undefined : tripPages.trips.length,
    memories: allMedia ? mediaCount : undefined,
    timeline: complete(notes) ? notes.items.length : undefined,
    badges: data?.badges ? data.badges.filter(code => badgeStyles.has(code)).length + earnedTravelBadges(data).length : undefined,
  }
  // Albums live under Memories; the old ?tab=collections links keep working.
  const section = tab === 'collections' ? 'memories' : tab
  const heading = t(tabs.find((v) => v.id === section)!.label)
  const ownHeading = !query.trim() && (tab === 'collections' ||
    (data && ['overview', 'timeline', 'trips', 'year', 'memories', 'badges'].includes(tab)))
  const albumTabs = <div role="group" aria-label={t('profile.travelMemories')} className="flex w-fit max-w-full gap-1 rounded-full border border-solid border-border-subtle bg-card p-1">
    {([['memories', 'profile.albumAllPhotos', Images, mediaCount + (allMedia ? '' : '+')], ['collections', 'profile.albumTab', Bookmark, complete(albums) ? String(albums.items.length) : '']] as const).map(([id, label, Icon, count]) => (
      <Button key={id} variant="ghost" className={cn('gap-2 rounded-full', tab === id && 'bg-primary/10 text-primary hover:bg-primary/10')} aria-pressed={tab === id} onClick={() => go(id)}><Icon size={15} aria-hidden="true" />{t(label)}{count && <span className="text-ui-caption tabular-nums text-muted-foreground">{count}</span>}</Button>
    ))}
  </div>
  return (
    <main className="@container [--soco-type-display:29px] [&_[data-slot=button]]:text-ui-body! [&_[data-slot=button]]:font-semibold! [&_[data-slot=button]:not(.rounded-full)]:rounded-ui-lg [&_[data-slot=button]>svg]:size-4.5 flex min-h-0 min-w-0 flex-1 flex-col bg-background text-foreground">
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
              .filter((v) => v.id !== 'passport' && v.id !== 'collections')
              .map(({ id, label, Icon }) => (
                <Button
                  key={id}
                  variant="ghost"
                  aria-current={section === id && !query.trim() ? 'page' : undefined}
                  className={cn(
                    'shrink-0 gap-2 px-3 lg:grow',
                    section === id && !query && 'bg-primary/10 font-semibold text-primary',
                  )}
                  disabled={isLocked(id)}
                  onClick={() => go(id)}
                >
                  <Icon size={18} />
                  {t(label)}
                  {isLocked(id) && <span className="rounded-full bg-muted px-2 text-ui-caption">Beta</span>}
                </Button>
              ))}
          </nav>
          <div className="relative hidden w-sidebar-expanded @journey-desktop:sticky @journey-desktop:top-3 @journey-desktop:z-20 @journey-desktop:block">
            <ExpandableSidebar collapsible={false} label={t('profile.travelJourney')} navLabel={t('profile.travelJourney')}
              className="relative inset-auto z-20 [&_.app-sidebar-link:not(.is-active)]:text-foreground before:rounded-ui-lg before:border before:border-border-subtle"
              header={<div className="mb-3 flex min-w-0 items-center gap-3 border-0 border-b border-solid border-border-subtle px-2 pb-4"><UserAvatar name={displayName} username={username} size="lg" storyStatus="none"/><div className="min-w-0"><strong dir="auto" className="block truncate text-ui-section" title={displayName}>{displayName}</strong><span className="block truncate text-ui-caption text-muted-foreground">@{username}</span></div></div>}
              countClassName="left-auto right-3 top-1/2 -translate-y-1/2 bg-muted text-muted-foreground"
              items={tabs.filter(v => v.id !== 'passport' && v.id !== 'collections').map(({id, label, Icon}) => ({key: id, label: t(label), Icon, count: counts[id], active: section === id && !query.trim(), disabled: isLocked(id), badge: isLocked(id) ? 'Beta' : undefined, action: () => go(id)}))} />
          </div>
          <div className="@container grid min-w-0 grid-cols-1 gap-4">
            {!ownHeading && <h2 className={query.trim() || tab === 'places' ? 'm-0 text-ui-display! font-bold' : 'sr-only'}>
              {query.trim() ? t('profile.travelSearch') : heading}
            </h2>}
            {tab === 'collections' && !query.trim() && albumTabs}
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
                    <JourneyPlaces request={request} onOpenId={onOpenId} photosFor={photosFor} onFind={setQuery}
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
                    {tab === 'overview' && <TripInvitations request={request} pendingOnly />}
                    {tab === 'overview' && (
                      <JourneyDashboard request={request} username={username} sessionKey={sessionKey} passport={passport} privateData={privateData} go={go}
                        openTrip={(id, day) => { go('trips'); setTripTarget({ id, day }) }}
                        tripPages={tripPages} placesCount={footprints.length} coverFor={coverFor}
                        journal={<JourneyNotes key={privateData.importRevision} request={request} username={username} compact onShow={id => { setNoteId(id); go('timeline') }} />}
                        memoryAction={memoryAction} />
                    )}
                    {tab === 'places' && (
                      <JourneyPlaces request={request} onOpenId={onOpenId} photosFor={photosFor} passport={passport} privateData={privateData} search="" onCheckIn={onCheckIn} onFind={setQuery}
                        planAction={destination => <ProfileTravelManager createOnOpen outline onCreated={id => { go('trips'); setTripTarget({ id }) }} coverFor={coverFor} destination={destination} sessionKey={sessionKey} request={request} username={username} passport={passport} />}
                        footprints={checkins.busy && !footprints.length ? <JourneyLoading><JourneyCardsSkeleton kind="places"/></JourneyLoading> : <FootprintPlaces places={footprints} target={targetPlace} onOpen={checkins.onOpen} more={checkins.more} />} />
                    )}
                    {tab === 'year' && (
                      <JourneyHighlights annual photosFor={photosFor} passport={passport} posts={posts} {...checkins} go={go} tripPages={tripPages} annualData={annual} />
                    )}
                    {tab === 'badges' && <JourneyBadges data={data} onAction={code => { if (code === 'first_checkin') onCheckIn(); else go(code === 'five_shared_trips' ? 'trips' : 'places') }} />}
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
                      <TravelAllTrips initialSelection={tripTarget} photosFor={photosFor} key={sessionKey + ':' + username} request={request} username={username} sessionKey={sessionKey} passport={passport} />
                    )}
                    {tab === 'memories' && (
                      <ProfileTravelPlaces key={albumRevision} posts={posts} {...checkins} showMap={false} gallery localAlbum={localAlbum}
                        action={memoryAction} tabs={albumTabs} />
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
