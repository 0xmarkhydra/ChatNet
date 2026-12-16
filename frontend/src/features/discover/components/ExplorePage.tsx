import { communityId } from '@/shared/utils/communityPath'
import { useUiTranslation, type UiCopyKey } from '@/shared/i18n/locale'
import { lazy, Suspense, useLayoutEffect, useRef, useState } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { ArrowRight, BookOpen, Compass, Hash, Lightbulb, MapPin, MapPinned, Navigation, UserPlus, UserRoundMinus, UserRoundCheck, MessageCircle, UsersRound, Languages } from 'lucide-react'
import { ErrorBoundary } from '../../../shared/ui/ErrorBoundary'
import { AsyncSectionFallback } from '../../../shared/ui/AsyncSectionFallback'
import type { DiscoverSectionProps } from '../types'
import { useExploreCommunities } from '../hooks/useExploreCommunities'
import CommunitySuggestions from './CommunitySuggestions'
import TopicCommunities from './TopicCommunities'
import ExplorePosts from './ExplorePosts'
import DestinationSpotlight from './DestinationSpotlight'
import { useExplorePeople } from '../hooks/useExplorePeople'
import UserAvatar from '../../../shared/ui/UserAvatar'
import { Button } from '../../../shared/ui/button'
import { cn } from '@/shared/lib/utils'
import sunrise from '@/shared/assets/travel/sun.webp'
import bay from '@/shared/assets/travel/p1.webp'
import cycling from '@/shared/assets/travel/bike.webp'
import lanterns from '@/shared/assets/travel/street.webp'
import beach from '@/shared/assets/travel/p5.webp'
import bridge from '@/shared/assets/travel/p3.webp'
import oldTown from '@/shared/assets/travel/yellow.webp'
import lake from '@/shared/assets/travel/p0.webp'
import '../styles/explore-page.css'

const NearbyExplorer = lazy(() => import('./NearbyExplorer'))

const PlaceDiscovery = lazy(() => import('./PlaceDiscovery'))

const tabs = [
  { id: 'all', title: 'common.all', icon: Compass, image: sunrise, intro: 'discover.heroTitle' },
  { id: 'topics', title: 'discover.topics', icon: Hash, image: lanterns, intro: 'discover.topicIntro' },
  { id: 'places', title: 'discover.places', icon: MapPinned, image: bay, intro: 'discover.placeIntro' },
  { id: 'people', title: 'discover.people', icon: UserPlus, image: cycling, intro: 'discover.peopleIntro' },
  { id: 'posts', title: 'discover.posts', icon: BookOpen, image: oldTown, intro: 'discover.postIntro' },
  { id: 'communities', title: 'discover.communities', icon: UsersRound, image: beach, intro: 'discover.communityIntro' },
  { id: 'recent', title: 'discover.recent', icon: Navigation, image: bridge, intro: 'discover.nearbyIntro' },
  { id: 'interpretation', title: 'calls.ambientTab', icon: Languages, image: lake, intro: 'calls.ambientTitle' },
] as const satisfies ReadonlyArray<{ id: string; title: UiCopyKey; icon: typeof Compass; image: string; intro: UiCopyKey }>
type ExploreTab = typeof tabs[number]['id']
const shortcuts = tabs.filter(item => item.id !== 'all' && item.id !== 'places')

function parseTab(value: string | null) {
  return tabs.find(tab => tab.id !== 'interpretation' && tab.id === value) ?? tabs[0]
}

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

  const [params, setParams] = useSearchParams()
  const [selectedTopic, setSelectedTopic] = useState<string | null>(null)
  const [nearbyError, setNearbyError] = useState('')
  const active = parseTab(params.get('tab'))
  const tab = active.id
  const boardId = tab === 'communities' ? communityId(params.get('community')) : undefined
  const joined = tab === 'communities' && params.get('scope') === 'joined'
  const page = useRef<HTMLElement>(null)
  const navigation = useRef<HTMLElement>(null)
  useLayoutEffect(() => {
    if (page.current) page.current.scrollTop = 0
    const current = navigation.current?.querySelector<HTMLElement>('[aria-current="page"]')
    current?.scrollIntoView?.({ block: 'nearest', inline: 'nearest' })
  }, [tab, boardId, joined])
  const communities = useExploreCommunities(props.request, props.sessionId, tab === 'all' || (tab === 'communities' && !boardId && !joined))
  const suggestions = useExplorePeople(props.request, tab === 'all' || tab === 'people')
  const peopleById = new Map(props.nearbyUsers.map(user => [user.id, user]))
  for (const user of suggestions.items) if (!peopleById.has(user.id)) peopleById.set(user.id, user)
  // Nearby scans and suggestion responses can include an already accepted friend.
  // Re-evaluate on every relationship update so accepting a request removes the card immediately.
  const keyword = props.scopedHeaderSearch ? props.globalSearch.trim().toLocaleLowerCase('vi-VN') : ''
  const matches = (...values: (string | undefined)[]) => !keyword || values.some(value => value?.toLocaleLowerCase('vi-VN').includes(keyword))
  const peopleItems = [...peopleById.values()].filter(user => props.friendRelationship(user.id) !== 'accepted' && matches(user.username, user.displayName))
  const peopleCount = peopleItems.length
  const topics = [...new Set(communities.items.map(item => typeof item.topic === 'string' ? item.topic.trim() : '').filter(Boolean))]
  const activeTopic = selectedTopic && topics.includes(selectedTopic) ? selectedTopic : null
  const filteredCommunities = communities.items.filter(item => (!activeTopic || item.topic === activeTopic || (typeof item.topic === 'string' && item.topic.trim() === activeTopic)) && matches(item.name, item.description, item.topic))
  const isEmptyAll = tab === 'all' && communities.status === 'ready' && communities.items.length === 0 && peopleCount === 0 && !suggestions.loading && !suggestions.error
  const showCommunities = tab === 'communities' || (tab === 'all' && (communities.status !== 'ready' || filteredCommunities.length > 0))

  function setTab(value: ExploreTab) {
    const next = new URLSearchParams(params)
    if (value === 'interpretation') { next.set('interpretation', '1'); setParams(next); return }
    if (value === tab && !params.has('topic') && !params.has('place') && !boardId) return
    next.delete('community')
    next.delete('scope')
    next.delete('topic')
    next.delete('place')
    if (value === 'all') next.delete('tab')
    else next.set('tab', value)
    setParams(next)
  }

  async function scanNearby() {
    if (props.nearbyBusy || props.nearbyScanning) return
    setNearbyError('')
    props.setGlobalSearch('')
    if (tab !== 'recent') setTab('recent')
    const error = await props.findNearby()
    if (error) setNearbyError(error)
  }

  const people = <section aria-labelledby="explore-people-title" className="explore-people">
    <div className="explore-section-heading"><h2 id="explore-people-title">{trUi('discover.suggestedPeople')}</h2></div>
    {suggestions.loading && peopleCount === 0 ? <p role="status">{trUi('common.ui.loadingSuggestions')}</p> : suggestions.error && peopleCount === 0 ? <div role="alert" className="explore-state">{suggestions.error} <button type="button" onClick={suggestions.retry}>{trUi("common.retry")}</button></div> : peopleCount === 0 ? <div className="explore-state explore-people-empty">
      <span className="explore-empty-icon" aria-hidden="true"><UsersRound size={22} /></span>
      <div className="explore-empty-copy"><strong>{trUi('discover.noConnections')}</strong><p>{trUi('discover.scanHint')}</p></div>
      <button type="button" onClick={() => setTab('recent')}><MapPin size={17} aria-hidden="true" /> {trUi('discover.exploreNearby')}</button>
    </div> : <div className="explore-people-grid">
      {(tab === 'all' ? peopleItems.slice(0, 3) : peopleItems).map(user => {
        const relationship = props.friendRelationship(user.id)
        const ActionIcon = relationship === 'outgoing' ? UserRoundMinus : relationship === 'incoming' ? UserRoundCheck : relationship === 'accepted' ? MessageCircle : UserPlus
        return <article key={user.id} className="explore-person relative isolate grid min-w-0 grid-cols-[auto_minmax(0,1fr)] items-center gap-ui-3">
        {tab === 'people' && <span aria-hidden="true" className="absolute inset-x-0 top-0 -z-10 h-16 rounded-t-ui-lg bg-linear-to-br from-primary/15 via-secondary to-transparent" />}
        <UserAvatar className="explore-person-avatar" name={user.displayName || user.username} username={user.username} online={user.online} />
        <div className="explore-person-info"><h3><Link className="text-inherit no-underline hover:underline" to={'/users/' + encodeURIComponent(user.username)}>{user.displayName || user.username}</Link></h3><p>@{user.username}</p></div>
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
    <div className="explore-near-radar" aria-hidden="true"><img src={bay} alt="" loading="lazy" className="size-full object-cover opacity-40" /></div>
    <button type="button" disabled={props.nearbyBusy} onClick={() => void scanNearby()}><MapPin size={18} aria-hidden="true" />{trUi("discover.nearbyScan")}</button>
  </section>

  const tips = <section className="explore-tips" aria-labelledby="explore-tips-title">
    <h2 id="explore-tips-title"><Lightbulb size={18} aria-hidden="true" /> {trUi('discover.tips')}</h2>
    <ul>
      <li>{trUi('discover.tipProfile')}</li>
      <li>{trUi('discover.tipScan')}</li>
      <li>{trUi('discover.tipCommunity')}</li>
    </ul>
  </section>

  const communitySuggestions = <>
    {(tab === 'all' || tab === 'communities') && topics.length > 0 && <section className="explore-topics grid-cols-1" aria-labelledby="explore-topics-title">
      <h2 id="explore-topics-title">{trUi('discover.groupTopics')}</h2>
      <div className="explore-topic-list">
        {topics.map(topic => <button type="button" key={topic}
          aria-pressed={activeTopic === topic}
          onClick={() => setSelectedTopic(current => current === topic ? null : topic)}>
          {topic}
        </button>)}
      </div>
    </section>}
    {showCommunities && <CommunitySuggestions communities={communities} items={filteredCommunities}
      title={trUi(tab === 'all' ? 'discover.communities' : 'common.ui.activeCommunities')}
      onViewAll={tab === 'all' && communities.items.length > 0 ? () => setTab('communities') : undefined} />}
    {tab === 'communities' && communities.hasMore && communities.status !== 'error' &&
      <Button variant="outline" disabled={communities.status === 'loading'} onClick={communities.loadMore}>
        {trUi(communities.status === 'loading' ? 'common.loading' : 'feed.communityLoadMore')}
      </Button>}
  </>

  // Keep navigation outside the scrolling pane on Web and PWA.
  // It remains visible when the content scrolls or the global header collapses.
  return <div className="explore-shell">
    <nav ref={navigation} className="explore-tabs" aria-label={trUi("common.ui.discoverCategories")}>
      {tabs.map(item => <button key={item.id} type="button" aria-current={tab === item.id ? 'page' : undefined}
        className={cn('inline-flex cursor-pointer items-center gap-ui-2 px-ui-3 focus-visible:ring-2 focus-visible:ring-ring', tab === item.id ? 'active' : 'hover:shadow-ui-sm')}
        onClick={() => setTab(item.id)}>
        <item.icon size={16} className={tab === item.id ? 'text-current' : 'text-primary'} aria-hidden="true" />
        {trUi(item.title)}
      </button>)}
    </nav>
    <main ref={page} className="explore-page @container">
      <h1 className="explore-visually-hidden">{trUi("discover.discover")}</h1>

      {tab !== 'all' && !boardId && !(tab === 'places' && params.get('place')) && !(tab === 'topics' && params.get('topic')) &&
        <header className="relative isolate flex min-h-24 items-center gap-ui-3 overflow-hidden rounded-ui-lg bg-foreground p-ui-4 text-primary-foreground @lg:min-h-32 @lg:p-ui-6">
          <img src={active.image} alt="" className="absolute inset-y-0 right-0 -z-20 h-full w-2/3 object-cover @lg:w-1/2" />
          <span aria-hidden="true" className="absolute inset-0 -z-10 bg-linear-to-r from-foreground from-35% via-foreground/80 via-60% to-transparent" />
          <active.icon className="shrink-0" size={24} aria-hidden="true" />
          <h2 className="max-w-1/2 text-balance wrap-anywhere">{trUi(active.intro)}</h2>
        </header>}

    {tab === 'all' && <>
      <section className="explore-feature" aria-labelledby="explore-feature-title">
        <img src={sunrise} alt="" className="absolute inset-0 size-full object-cover object-top" />
        <div aria-hidden="true" className="absolute inset-0 bg-linear-to-t from-foreground/95 via-foreground/80 via-65% to-transparent @2xl:bg-linear-to-r @2xl:from-foreground @2xl:via-foreground/75 @2xl:via-50%" />
        <div aria-hidden="true" className="absolute inset-y-0 right-[6%] hidden w-1/3 items-center @3xl:flex">
          <img src={bay} alt="" className="absolute left-0 h-3/5 w-3/5 -rotate-6 rounded-ui-md border-4 border-solid border-card object-cover shadow-ui-md" />
          <img src={lanterns} alt="" className="absolute right-0 h-2/3 w-1/2 rotate-6 rounded-ui-md border-4 border-solid border-card object-cover shadow-ui-md" />
        </div>
        <div className="explore-feature-content">
          <div className="max-w-md pt-ui-8 @2xl:pt-0 @2xl:w-3/5">
            <h2 id="explore-feature-title" className="text-balance">{trUi('discover.heroTitle')}</h2>
            <p>{trUi('discover.heroHint')}</p>
            <div className="explore-feature-actions">
              <button type="button" className="explore-feature-primary hover:shadow-ui-md" onClick={() => setTab('places')}>
                <MapPinned size={20} aria-hidden="true" />{trUi('discover.findDestination')}<ArrowRight size={16} aria-hidden="true" />
              </button>
            </div>
          </div>
        </div>
      </section>
      <section className="explore-shortcuts" aria-labelledby="explore-shortcuts-title">
        <h2 id="explore-shortcuts-title">{trUi("discover.quickDiscover")}</h2>
        <div className="explore-shortcut-grid grid grid-cols-2 gap-ui-3 @lg:grid-cols-3 @4xl:grid-cols-6">
          {shortcuts.map(({ id, title, image, icon: Icon }) => (
            <Button key={id} variant="ghost" onClick={() => setTab(id)}
              className="group relative isolate h-auto min-h-28 min-w-0 flex-col items-start justify-between overflow-hidden rounded-ui-lg bg-foreground p-ui-3 text-left whitespace-normal text-primary-foreground shadow-ui-sm hover:bg-foreground @4xl:min-h-36">
              <img src={image} alt="" className="absolute inset-0 -z-20 size-full object-cover motion-safe:transition-transform motion-safe:group-hover:scale-105" />
              <span aria-hidden="true" className="absolute inset-0 -z-10 bg-linear-to-t from-foreground via-foreground/40 to-transparent" />
              <span className="grid size-8 place-items-center rounded-full bg-card text-foreground"><Icon size={16} aria-hidden="true" /></span>
              <strong className="text-ui-body leading-tight wrap-anywhere">{trUi(title)}</strong>
            </Button>
          ))}
        </div>
      </section>
    </>}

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
      <div className="explore-main-column grid-cols-1">
        {tab === 'places' && <ErrorBoundary fallback={retry => <AsyncSectionFallback title={trUi('discover.places')} onRetry={retry} />}>
          <Suspense fallback={<p role="status">{trUi('common.loadingDots')}</p>}>
            <PlaceDiscovery key={props.sessionId} request={props.request} placeId={params.get('place')} search={props.scopedHeaderSearch ? props.globalSearch : ''} />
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
              <button type="button" className="explore-step-primary" disabled={props.nearbyBusy} onClick={() => void scanNearby()}>{trUi("discover.nearbyScan")}</button>
            </article>
            <article className="explore-step">
              <span className="explore-step-number" aria-hidden="true">2</span>
              <h3>{trUi('discover.joinOrCreate')}</h3>
              <p>{trUi('discover.publicCommunities')}</p>
              <button type="button" onClick={() => setTab('communities')}>{trUi('discover.viewCommunities')}</button>
            </article>
          </div>
          <p className="explore-empty-community">{trUi('discover.noPublicCommunities')}</p>
        </section>}
        {tab === 'all' && <DestinationSpotlight request={props.request} onSeeAll={() => setTab('places')} />}
        {(tab === 'topics' || tab === 'all') && <TopicCommunities key={params.get('topic') || ''} request={props.request} query={props.scopedHeaderSearch ? props.globalSearch : ''} preview={tab === 'all'} initialTopic={tab === 'topics' ? params.get('topic') || undefined : undefined} onSelectTopic={(name, replace = false) => {
          const next = new URLSearchParams(params)
          next.set('tab', 'topics')
          if (name) next.set('topic', name)
          else next.delete('topic')
          setParams(next, { replace })
        }} />}
        {tab === 'communities' && props.renderCommunities
          ? props.renderCommunities(boardId, props.scopedHeaderSearch ? props.globalSearch : '', communitySuggestions)
          : communitySuggestions}
        {tab === 'people' && people}
        {(tab === 'all' || tab === 'posts') && <ExplorePosts request={props.request} query={props.scopedHeaderSearch ? props.globalSearch : undefined} preview={tab === 'all'} onViewAll={() => setTab('posts')} />}
      </div>
      {tab === 'all' && <aside className="explore-rail grid-cols-1" aria-label={trUi("common.ui.discoverSuggestions")}>
        {(peopleCount > 0 || suggestions.error || suggestions.loading) && people}
        {nearby}
        {tips}
      </aside>}
    </div>}
    </main>
  </div>
}