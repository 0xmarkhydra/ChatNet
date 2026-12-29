import { communityId } from '@/shared/utils/communityPath'
import { Hash, MapPinned, BookOpen, Navigation } from 'lucide-react'
import bay from '@/shared/assets/travel/p1.webp'
import cycling from '@/shared/assets/travel/bike.webp'
import lanterns from '@/shared/assets/travel/street.webp'
import beach from '@/shared/assets/travel/p5.webp'
import bridge from '@/shared/assets/travel/p3.webp'
import oldTown from '@/shared/assets/travel/yellow.webp'
import DiscoverNavigation, { parseTab, type ExploreTab } from './DiscoverNavigation'
import DiscoverSearch from './DiscoverSearch'
import DiscoverLoading from './DiscoverLoading'
import { formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { lazy, Suspense, useLayoutEffect, useRef, useState } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { MapPin, UserPlus, UserRoundMinus, UserRoundCheck, MessageCircle, UsersRound } from 'lucide-react'
import { ErrorBoundary } from '../../../shared/ui/ErrorBoundary'
import { AsyncSectionFallback } from '../../../shared/ui/AsyncSectionFallback'
import type { DiscoverSectionProps } from '../types'
import { useExploreCommunities } from '../hooks/useExploreCommunities'
import CommunitySuggestions from './CommunitySuggestions'
import TravelCompanions from './TravelCompanions'
import TopicCommunities, { type TopicFilters } from './TopicCommunities'
import ExplorePosts from './ExplorePosts'
import SavedPlacesPanel from './SavedPlacesPanel'
import { useExplorePeople } from '../hooks/useExplorePeople'
import UserAvatar from '../../../shared/ui/UserAvatar'
import { Button } from '../../../shared/ui/button'
import DestinationPreview from './DestinationPreview'
import DiscoverMapHero from './DiscoverMapHero'
import { DESKTOP_QUERY, useMediaQuery } from '@/shared/hooks/useMediaQuery'
import '../styles/explore-page.css'

const banners = {
  topics: { icon: Hash, image: lanterns, intro: 'discover.topicIntro' },
  places: { icon: MapPinned, image: bay, intro: 'discover.placeIntro' },
  people: { icon: UserPlus, image: cycling, intro: 'discover.peopleIntro' },
  posts: { icon: BookOpen, image: oldTown, intro: 'discover.postIntro' },
  communities: { icon: UsersRound, image: beach, intro: 'discover.communityIntro' },
  recent: { icon: Navigation, image: bridge, intro: 'discover.nearbyIntro' },
} as const

const NearbyExplorer = lazy(() => import('./NearbyExplorer'))

const TravelCommunity = lazy(() => import('./TravelCommunity'))
const PlaceDiscovery = lazy(() => import('./PlaceDiscovery'))

function friendLabel(relationship: ReturnType<DiscoverSectionProps['friendRelationship']>, trUi: ReturnType<typeof useUiTranslation>) {
  return relationship === 'accepted' ? trUi('chat.message')
    : relationship === 'incoming' ? trUi('common.accept')
      : relationship === 'outgoing' ? trUi('contacts.cancelInvitation') : trUi('contacts.addFriend')
}

export default function ExplorePage(props: DiscoverSectionProps) {
  return <ExplorePageContent key={props.sessionId} {...props} />
}

function ExplorePageContent(props: DiscoverSectionProps) {
  const trUi = useUiTranslation()
  const locale = useUiLocale()

  const [params, setParams] = useSearchParams()
  const desktop = useMediaQuery(DESKTOP_QUERY)
  const [topicFilters,setTopicFilters]=useState<TopicFilters>({})
  const [selectedTopic, setSelectedTopic] = useState<string | null>(null)
  const [remoteTopic, setRemoteTopic] = useState('')
  const [nearbyError, setNearbyError] = useState('')
  const tab = parseTab(params.get('tab'))
  const boardId = tab === 'communities' ? communityId(params.get('community')) : undefined
  const joined = tab === 'communities' && params.get('scope') === 'joined'
  const active = tab === 'all' || tab === 'interpretation' || tab === 'companions' || tab === 'travel' || tab === 'saved' ? undefined : banners[tab]
  const pane = useRef<HTMLElement>(null)
  const offsets = useRef(new Map<string, number>())
  const placeId = params.get('place')
  const topicId=params.get('topic')
  const screen = placeId || topicId || boardId ? 'detail' : joined ? 'joined' : tab
  useLayoutEffect(() => {
    const node = pane.current
    if (!node) return
    if (node.animate && !window.matchMedia?.('(prefers-reduced-motion: reduce)').matches) {
      node.animate([{opacity:0.65,transform:'translateY(4px)'},{opacity:1,transform:'translateY(0)'}],{duration:160,easing:'ease-out'})
    }
    const offset = offsets.current.get(screen) ?? 0
    node.scrollTop = offset
    if (!offset || node.scrollTop === offset || typeof ResizeObserver === 'undefined') return
    const observer = new ResizeObserver(() => {
      node.scrollTop = offset
      if (node.scrollTop === offset) observer.disconnect()
    })
    const content = node.querySelector('.explore-main-column')
    if (content) observer.observe(content)
    const stop = () => observer.disconnect()
    node.addEventListener('wheel', stop, { once: true })
    node.addEventListener('touchstart', stop, { once: true })
    return () => {
      observer.disconnect()
      node.removeEventListener('wheel', stop)
      node.removeEventListener('touchstart', stop)
    }
  }, [screen, placeId, topicId, boardId])
  const [groupSearch,setGroupSearch]=useState('')
  const communityQuery = (tab==='communities' ? groupSearch : '') || (props.scopedHeaderSearch ? props.globalSearch : '')
  const communities = useExploreCommunities(props.request, props.sessionId, tab === 'all' || (tab === 'communities' && !boardId && !joined),communityQuery,remoteTopic)
  const suggestions = useExplorePeople(props.request, tab === 'all' || tab === 'people')
  const peopleById = new Map(props.nearbyUsers.map(user => [user.id, user]))
  for (const user of suggestions.items) if (!peopleById.has(user.id)) peopleById.set(user.id, user)
  // Nearby scans and suggestion responses can include an already accepted friend.
  // Re-evaluate on every relationship update so accepting a request removes the card immediately.
  const keyword = props.scopedHeaderSearch ? props.globalSearch.trim().toLocaleLowerCase('vi-VN') : ''
  const matches = (...values: (string | undefined)[]) => !keyword || values.some(value => value?.toLocaleLowerCase('vi-VN').includes(keyword))
  const peopleItems = [...peopleById.values()].filter(user => props.friendRelationship(user.id) !== 'accepted' && matches(user.username, user.displayName))
  const commonGroups = new Map(suggestions.items.map(item => [item.id, item.mutualGroups]))
  const peopleCount = peopleItems.length
  const topics = [...new Set([...(remoteTopic ? [remoteTopic] : []), ...communities.topics, ...communities.items.map(item => typeof item.topic === 'string' ? item.topic.trim() : '').filter(Boolean)])]
  const activeTopic = selectedTopic && topics.includes(selectedTopic) ? selectedTopic : null
  const filteredCommunities = communities.items.filter(item => (!activeTopic || item.topic === activeTopic || (typeof item.topic === 'string' && item.topic.trim() === activeTopic)))
  const isEmptyAll = tab === 'all' && communities.status === 'ready' && communities.items.length === 0 && peopleCount === 0 && !suggestions.loading && !suggestions.error
  const showCommunities = tab === 'communities' || (tab === 'all' && (!!activeTopic || communities.status !== 'ready' || filteredCommunities.length > 0))

  function setTab(value: ExploreTab) {
    const next = new URLSearchParams(params)
    if (value === 'interpretation') { next.set('interpretation', '1'); setParams(next); return }
    if (value === tab && !boardId && !joined && !params.has('topic') && !params.has('place')) return
    next.delete('community')
    next.delete('scope')
    next.delete('topic')
    next.delete('place')
    if (value === 'all') next.delete('tab')
    else next.set('tab', value)
    setParams(next)
  }

  function searchDestination(query: string) {
    const next = new URLSearchParams(params)
    next.set('tab', 'places')
    for (const key of ['region','category','bookmarks','map']) next.delete(key)
    next.set('destination', query)
    offsets.current.delete('places')
    next.delete('place')
    setParams(next)
  }

  async function scanNearby() {
    if (props.nearbyBusy || props.nearbyScanning) return
    setNearbyError('')
    props.setGlobalSearch('')
    const error = await props.findNearby()
    if (error) setNearbyError(error)
  }

  const people = <section aria-labelledby="explore-people-title" className="explore-people">
    <div className="explore-section-heading flex-wrap"><h2 id="explore-people-title">{trUi('discover.suggestedPeople')}</h2><Button variant="secondary" className="h-auto min-h-control-touch gap-2 whitespace-normal px-3" onClick={()=>setTab('companions')}><UsersRound size={16}/>{trUi('discover.companions')}</Button></div>
    {suggestions.loading && peopleCount === 0 ? <DiscoverLoading layout="people" label={trUi('common.ui.loadingSuggestions')}/> : suggestions.error && peopleCount === 0 ? <div role="alert" className="explore-state">{suggestions.error} <Button variant="outline" className="min-h-control-touch" onClick={suggestions.retry}>{trUi("common.retry")}</Button></div> : peopleCount === 0 ? <div className="explore-state explore-people-empty">
      <span className="explore-empty-icon" aria-hidden="true"><UsersRound size={22} /></span>
      <div className="explore-empty-copy"><strong>{trUi('discover.noConnections')}</strong><p>{trUi('discover.scanHint')}</p></div>
      <Button variant="outline" className="h-auto min-h-control-touch whitespace-normal" onClick={() => setTab('recent')}><MapPin size={17} aria-hidden="true" /> {trUi('discover.exploreNearby')}</Button>
    </div> : <div className="explore-people-grid">
      {(tab === 'all' ? peopleItems.slice(0, 3) : peopleItems).map(user => {
        const relationship = props.friendRelationship(user.id)
        const shared = commonGroups.get(user.id) ?? 0
        const ActionIcon = relationship === 'outgoing' ? UserRoundMinus : relationship === 'incoming' ? UserRoundCheck : relationship === 'accepted' ? MessageCircle : UserPlus
        return <article key={user.id} className="explore-person grid min-w-0 grid-cols-[auto_minmax(0,1fr)] items-center gap-ui-3">
        <UserAvatar className="explore-person-avatar" name={user.displayName || user.username} username={user.username} online={user.online} />
        <div className="explore-person-info"><h3><Link className="text-inherit no-underline hover:underline" to={'/users/' + encodeURIComponent(user.username)}>{user.displayName || user.username}</Link></h3><p>@{user.username}</p>
          {Number.isSafeInteger(shared) && shared > 0 && <span className="text-ui-caption font-medium text-primary">{trUi('discover.sharedGroups',{count:formatUiNumber(shared,locale)})}</span>}
        </div>
        <Button variant={relationship === 'outgoing' ? 'outline' : 'secondary'} size="sm" className="col-span-2 h-auto min-h-control-touch w-full min-w-0 whitespace-normal px-ui-3 py-ui-2 text-center text-ui-label leading-tight" disabled={props.friendActionBusy === user.id} onClick={() => void props.actOnFriend(user)}>
          <ActionIcon size={16} aria-hidden="true" />
          <span className="min-w-0 wrap-anywhere">{friendLabel(relationship, trUi)}</span>
        </Button>
      </article>})}
    </div>}
  </section>

  const nearby = <section className="explore-near" aria-labelledby="explore-near-title">
    <h2 id="explore-near-title">{trUi('discover.nearYou')}</h2>
    <p>{trUi('discover.nearHint')}</p>
    <div className="explore-near-radar" aria-hidden="true" />
    <Button variant="outline" className="h-auto min-h-control-touch whitespace-normal" disabled={props.nearbyBusy} onClick={() => setTab('recent')}><MapPin size={18} aria-hidden="true" />{trUi("discover.nearbyScan")}</Button>
  </section>

  const communitySuggestions = <>
      {tab === 'communities' && <DiscoverSearch label="discover.groupSearch" value={groupSearch} onChange={value=>{setGroupSearch(value);setSelectedTopic(null);setRemoteTopic('')}}/>}
      {(tab === 'all'||tab==='communities') && topics.length > 0 && <section className="explore-topics" aria-labelledby="explore-topics-title">
        <h2 id="explore-topics-title">{trUi('discover.groupTopics')}</h2>
        <div className="explore-topic-list [&>button]:min-h-control-touch">
          {(tab==='all' ? topics.slice(0,6) : topics).map(topic => <Button variant="outline" className="min-h-control-touch rounded-full text-ui-label" key={topic}
            aria-pressed={activeTopic === topic}
            onClick={() => {
              const next = activeTopic === topic ? null : topic
              setSelectedTopic(next)
              if (remoteTopic || communities.next || communities.topics.length) setRemoteTopic(next ?? '')
            }}>
            {topic}
          </Button>)}
        </div>
      </section>}
        {showCommunities && <CommunitySuggestions communities={communities} items={tab==='all'?filteredCommunities.slice(0,4):filteredCommunities}
          title={trUi("discover.communities")}
          showMore={tab==='communities'} onViewAll={tab === 'all' && communities.items.length > 0 ? () => setTab('communities') : undefined} />}
  </>

  return <div className="explore-shell [--soco-muted:color-mix(in_srgb,var(--soco-text)_72%,var(--soco-surface))]">
    <DiscoverNavigation tab={tab} onSelect={setTab}/>
    <main ref={pane} className="explore-page" onScroll={event => {
      if (screen !== 'detail') offsets.current.set(screen, event.currentTarget.scrollTop)
    }}>
      <h1 className="explore-visually-hidden">{trUi("discover.discover")}</h1>
      {active && !boardId && !(tab === 'places' && params.get('place')) && !(tab === 'topics' && params.get('topic')) &&
        <header className="relative isolate flex min-h-24 items-center gap-ui-3 overflow-hidden rounded-ui-lg bg-foreground p-ui-4 text-primary-foreground @lg:min-h-32 @lg:p-ui-6">
          <img src={active.image} alt="" className="absolute inset-y-0 right-0 -z-20 h-full w-2/3 object-cover @lg:w-1/2" />
          <span aria-hidden="true" className="absolute inset-0 -z-10 bg-linear-to-r from-foreground from-35% via-foreground/80 via-60% to-transparent" />
          <active.icon className="shrink-0" size={24} aria-hidden="true" />
          <h2 className="max-w-1/2 text-balance wrap-anywhere">{trUi(active.intro)}</h2>
        </header>}
      {/* Desktop opens on the map; phones keep the photo row. */}
      {tab === 'all' && (desktop
        ? <DiscoverMapHero request={props.request} search={keyword} onSearch={searchDestination} />
        : <DestinationPreview request={props.request} search={keyword} onSearch={searchDestination} />)}
      {tab === 'all' && <Button variant="outline" className="min-h-control-touch justify-self-start" onClick={() => setTab('places')}>{trUi('discover.findDestination')}</Button>}

    {tab === 'recent' ? <ErrorBoundary fallback={retry => <AsyncSectionFallback title={trUi("common.recent")} onRetry={retry} />}>
      <Suspense fallback={<AsyncSectionFallback title={trUi("common.recent")} loading />}>
        <NearbyExplorer headerSearch={props.scopedHeaderSearch} query={props.globalSearch} onQueryChange={props.setGlobalSearch}
          users={props.nearbyUsers} peopleBusy={props.nearbyBusy} peopleScanning={props.nearbyScanning}
          peopleActive={props.nearbyUntil > 0} peopleRadiusKm={props.nearbyRadiusKm}
          resultRadiusKm={props.nearbyResultRadiusKm} onPeopleRadiusChange={props.setNearbyRadiusKm}
          peopleError={nearbyError} onScanPeople={scanNearby} onStopPeople={async () => { setNearbyError(''); await props.stopNearby() }}
          friendActionBusy={props.friendActionBusy} onFriendAction={props.actOnFriend}
          getFriendActionLabel={user => friendLabel(props.friendRelationship(user.id), trUi)} />
      </Suspense>
    </ErrorBoundary> : <div className={tab === 'all' ? 'explore-content-layout' : 'explore-content-layout explore-content-layout-single'}>
      <div className="explore-main-column">
        {tab === 'places' && <ErrorBoundary fallback={retry => <AsyncSectionFallback title={trUi('discover.places')} onRetry={retry} />}>
          <Suspense fallback={<DiscoverLoading layout="places"/>}>
            <PlaceDiscovery key={props.sessionId + ':' + (props.lastCheckIn ?? 0)} username={props.username} onCheckIn={props.onCheckIn} request={props.request} placeId={params.get('place')} search={props.scopedHeaderSearch ? props.globalSearch : ''} />
          </Suspense>
        </ErrorBoundary>}
        {isEmptyAll && <section className="explore-get-started" aria-labelledby="explore-get-started-title">
          <h2 id="explore-get-started-title">{trUi('discover.getStarted')}</h2>
          <p>{trUi('discover.twoSteps')}</p>
          <div className="explore-step-grid">
            <article className="explore-step">
              <span className="explore-step-number" aria-hidden="true">1</span>
              <h3>{trUi('discover.findNear')}</h3>
              <p>{trUi('discover.enableNearbyHint')}</p>
              <Button className="explore-step-primary h-auto min-h-control-touch whitespace-normal text-primary-foreground!" disabled={props.nearbyBusy} onClick={() => setTab('recent')}>{trUi("discover.nearbyScan")}</Button>
            </article>
            <article className="explore-step">
              <span className="explore-step-number" aria-hidden="true">2</span>
              <h3>{trUi('discover.joinOrCreate')}</h3>
              <p>{trUi('discover.publicCommunities')}</p>
              <Button variant="outline" className="h-auto min-h-control-touch whitespace-normal" onClick={() => setTab('communities')}>{trUi('discover.viewCommunities')}</Button>
            </article>
          </div>
          <p className="explore-empty-community">{trUi('discover.noPublicCommunities')}</p>
        </section>}
        {(tab === 'topics' || tab === 'all') && <TopicCommunities key={'topic:' + (topicId || tab)} filters={tab==='topics'?topicFilters:undefined} onFiltersChange={setTopicFilters} request={props.request} query={props.scopedHeaderSearch ? props.globalSearch : ''} preview={tab === 'all'} initialTopic={tab === 'topics' ? params.get('topic') || undefined : undefined} onSelectTopic={(name, replace = false) => {
          const next = new URLSearchParams(params)
          next.set('tab', 'topics')
          if (name) next.set('topic', name)
          else next.delete('topic')
          setParams(next, { replace })
        }} />}
        {tab === 'communities' && props.renderCommunities
          ? props.renderCommunities(boardId, props.scopedHeaderSearch ? props.globalSearch : '', communitySuggestions)
          : communitySuggestions}
        {tab === 'saved' && <SavedPlacesPanel request={props.request} />}
        {tab === 'people' && people}
        {tab === 'travel' && <ErrorBoundary fallback={retry => <AsyncSectionFallback title={trUi('discover.hubNav')} onRetry={retry} />}>
          <Suspense fallback={<p role="status">{trUi('common.loadingDots')}</p>}>
            <TravelCommunity key={JSON.stringify([props.sessionId, placeId, topicId, keyword])} request={props.request}
              initialPlace={placeId ?? ''} initialTopic={topicId ?? ''} search={props.scopedHeaderSearch ? props.globalSearch : ''} />
          </Suspense>
        </ErrorBoundary>}
        {tab === 'companions' && <TravelCompanions request={props.request} friendRelationship={props.friendRelationship} friendActionBusy={props.friendActionBusy} actOnFriend={props.actOnFriend}/>}
        {(tab === 'all' || tab === 'posts') && <ExplorePosts key={'posts:' + tab} request={props.request} query={props.scopedHeaderSearch ? props.globalSearch : undefined} preview={tab === 'all'} onViewAll={() => setTab('posts')} />}
      </div>
      {tab === 'all' && <aside className="explore-rail" aria-label={trUi("common.ui.discoverSuggestions")}>
        {(peopleCount > 0 || suggestions.error || suggestions.loading) && people}
        {nearby}
      </aside>}
    </div>}
    </main>
  </div>
}
