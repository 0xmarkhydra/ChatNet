import ProfileJourney from './ProfileJourney'
import ProfileJourneyLine, { ProfileJourneyFilter } from './ProfileJourneyLine'
import ProfileTravelStats from './ProfileTravelStats'
import ProfilePlacePhotos, { placePhotoStops } from './ProfilePlacePhotos'
import ProfileNextPoll from './ProfileNextPoll'
import { useProfileJourney } from '../hooks/useProfileJourney'
import { useTravelSocial } from '../hooks/useTravelSocial'
import { userLabel } from '@/shared/utils/userLabel'
import ProfileTravelPlaces from './ProfileTravelPlaces'
import { useTravelPassport } from '../hooks/useTravelPassport'
import ProfileTravelRegions from './ProfileTravelRegions'
import { useUiTranslation } from '@/shared/i18n/locale'
import { StoryHighlights } from '../../feed'
import VisitorProfileHero from './VisitorProfileHero'
import ProfileTabs, { ProfileMobileTabs } from './ProfileTabs'
import ProfileMediaGallery from './ProfileMediaGallery'
import { selectProfileMedia } from '../utils/profileMedia'
import ProfileTimelineSkeleton from './ProfileTimelineSkeleton'
import ProfileDetailsCard from './ProfileDetailsCard'
import { profileAboutCardClass, profileAsideClass, profileBlankClass, profileCardTitleClass, profileColumnsClass, profileErrorButtonClass, profileErrorButtonWrapClass, profileErrorClass, profileMorePostsClass, profileMorePostsWrapClass, profilePanelClass, profilePostFeedClass, profileRecentClass, profileRecentGridClass, profileRecentHeadingClass, profileRecentLinkClass, profileRecentLinkWrapClass, profileRecentTileClass, profileSubsectionClass } from './profilePageStyles'
import { useContext, useEffect, useRef, useState, type CSSProperties } from 'react'
import { SessionContext } from '@/shared/context/SessionContext'
import { MapPin } from 'lucide-react'
import { FeedPostCard } from '../../feed'
import type { Post } from '../../feed'
import type { FriendSearchResult } from '../../contacts'
import '../styles/visitor-profile.css'
import { cn } from '@/shared/lib/utils'
import { useVisitorProfileController } from '../hooks/useVisitorProfileController'

type Props = {
 username: string
 mobile?: boolean
 friendOnline?: boolean
 request: (path: string, init?: RequestInit) => Promise<Response>
 currentUser: string
 token: string
 targetLanguage: string
 relationship: (id: number) => string
 friendBusy: number | null
 onFriend: (user: FriendSearchResult) => Promise<void>
 onRemoveFriend: (user: FriendSearchResult) => Promise<void>
 onMessage: (username: string) => Promise<void>
 onOpenOriginal?: (id: number) => void
 onShareToChat?: (url: string) => void
 onRepostChanged?: () => void
 onPostOpen: (post: Post) => void
 onReactionUsers: (post: Post) => void
 onUserOpen?: (username: string) => void
 onEditPost?: (post: Post) => void
 taggedNames?: Record<string, string>
 onUpdated: (post: Post) => void
 updates: Post[]
 onDeleted: (id: number) => void
 feedback: (message: string, kind?: 'success' | 'error' | 'warning' | 'info') => void
}
export default function VisitorProfile({ username, mobile = false, friendOnline, request, currentUser, token, targetLanguage, relationship, friendBusy, onFriend, onRemoveFriend, onMessage, onPostOpen, onOpenOriginal, onRepostChanged, onShareToChat, onReactionUsers, onUserOpen, onEditPost, taggedNames, onUpdated, updates, onDeleted, feedback }: Props) {
  const trUi = useUiTranslation()

 const {
  profile, relation, visiblePosts, loading, error, more, canShowTimeline,
  scroller, tabs, visibleTab, setActiveTab, like, likePreviews, preview,
  loadMore, update, remove, postFeedback, retryTimeline, friendAction, removeFriendAction,
 } = useVisitorProfileController({ username, request, currentUser, token, relationship, onFriend, onRemoveFriend, onUpdated, updates, onDeleted, feedback })
 const passport = useTravelPassport({ request, username, sessionKey: token, owner: false, enabled: Boolean(profile) && canShowTimeline, revision: relation })
 const social = useTravelSocial({ request, username, sessionKey: token + ':' + relation, enabled: Boolean(profile) && canShowTimeline })
 const journey = useProfileJourney({ request, username, sessionKey: token, owner: false, passport, posts: visiblePosts })
 const session = useContext(SessionContext)?.session
 const ownPassport = useTravelPassport({ request, username: currentUser, sessionKey: session?.sessionId, owner: true, enabled: Boolean(passport.data?.provinces?.length) })
 const ownProvinces = new Set(ownPassport.data?.provinces?.map(province => province.code) ?? [])
 const displayName = userLabel(profile?.displayName, username)
 const theirs = passport.data?.provinces?.map(province => province.code) ?? []
 const comparison = { theirs, mine: [...ownProvinces], catalog: passport.catalog?.provinces ?? [], name: displayName }
 const placePhotos = placePhotoStops(journey.stops)
 const timelinePosts = journey.keep ? visiblePosts.filter(journey.keep) : visiblePosts
 const [sidebarTop,setSidebarTop]=useState(16)
 const sidebar=useRef<HTMLElement>(null)
 const action=trUi(relation==='incoming'?'profile.acceptFriendRequest':relation==='accepted'?'contacts.friends':relation==='outgoing'?'contacts.cancelInvitation':'contacts.addFriend')
 const media=selectProfileMedia(visiblePosts)
 useEffect(()=>{
  const element=sidebar.current
  const viewport=scroller.current
  if(!element||!viewport||typeof ResizeObserver==='undefined')return
  const measure=()=>setSidebarTop(Math.min(16,viewport.clientHeight-element.getBoundingClientRect().height-16))
  const observer=new ResizeObserver(measure)
  observer.observe(element)
  observer.observe(viewport)
  measure()
  return()=>observer.disconnect()
 },[profile?.username,visibleTab,scroller])
 return <section className={cn('visitor-profile relative flex min-h-0 min-w-0 flex-1 flex-col motion-reduce:[&_*]:animate-none motion-reduce:[&_*]:scroll-auto motion-reduce:[&_*]:transition-none', mobile ? 'visitor-profile-mobile bg-card font-sans text-foreground' : 'bg-surface-page text-foreground')} aria-label={trUi("common.ui.userProfile")}>
  <div className={cn('visitor-scroll min-h-0 flex-1 overflow-y-auto overscroll-contain', !mobile && '[scrollbar-gutter:stable]')} ref={scroller}><div className={cn('visitor-content mx-auto box-border w-full min-w-0 max-w-273 pt-0', mobile ? 'px-0 pb-24' : 'px-4 pb-8.5 app-mobile:px-3')}>
   {profile&&<>
    <VisitorProfileHero
      profile={profile}
      stats={<ProfileTravelStats passport={passport.data} friendCount={profile.friendCount} stacked={mobile} />}
      mobile={mobile}
      online={friendOnline}
      relation={relation}
      friendBusy={friendBusy}
      action={action}
      request={request}
      onMessage={onMessage}
      onFriendAction={friendAction}
      onRemoveFriendAction={removeFriendAction}
    />
    <div className="bg-card">
      <ProfileJourneyLine newestFirst={mobile} journey={journey} comparison={comparison} social={social} className={mobile ? 'px-ui-4' : 'mx-auto box-border w-full max-w-profile-page px-ui-4'}
        onOpenTravel={() => setActiveTab('travel')} onSelect={() => setActiveTab('posts')} onAskJoin={() => void onMessage(profile.username)} />
    </div>
    {mobile ? <ProfileMobileTabs tabs={tabs} active={visibleTab} onChange={setActiveTab} /> : <ProfileTabs idPrefix="visitor-profile" tabs={tabs} active={visibleTab} onChange={setActiveTab} className="app-desktop:min-h-14 app-desktop:gap-0 app-desktop:px-0 app-desktop:shadow-none" />}
    <div className={mobile ? "grid min-w-0 gap-ui-4 px-ui-4" : profileColumnsClass}>
      {visibleTab !== 'travel' && (!mobile || visibleTab==='posts') && <aside ref={sidebar} className={mobile ? "grid min-w-0 gap-ui-6 py-ui-2" : profileAsideClass} style={{'--profile-aside-top':sidebarTop+'px'} as CSSProperties}>
        <ProfileDetailsCard username={profile.username} city={profile.city} workplace={profile.workplace} school={profile.school} iconEdit={mobile} />
        <StoryHighlights key={profile.username} request={request} username={profile.username} className={mobile ? undefined : profileAboutCardClass} mobileProfile={mobile} />
        {!mobile && <ProfileNextPoll social={social} visitorOf={displayName} />}
        {!mobile && placePhotos.length > 0 && <ProfilePlacePhotos stops={journey.stops} complete={!more && !loading} onShowAll={()=>setActiveTab('image')} onSelect={id=>{journey.select(id);setActiveTab('posts')}} />}
        {!mobile && placePhotos.length === 0 && media.some(item=>item.attachment.kind==='image')&&<section className={profileRecentClass}><div className={profileRecentHeadingClass}><h2 className={profileCardTitleClass}>{trUi("common.photos")}</h2><span className={profileRecentLinkWrapClass}><button type="button" className={profileRecentLinkClass} onClick={()=>setActiveTab('image')}>{trUi("common.seeAll")}</button></span></div><div className={profileRecentGridClass}>{media.filter(item=>item.attachment.kind==='image').slice(0,5).map(({postId,attachment,index})=><button type="button" className={profileRecentTileClass} key={`${postId}:${attachment.id??attachment.storageRef}:${index}`} aria-label={trUi("common.ui.viewPostPhoto")} onClick={()=>setActiveTab('image')}><img src={attachment.url} alt={attachment.name||trUi("feed.postPhoto")} loading="lazy"/></button>)}</div></section>}
      </aside>}
      <section id="visitor-profile-tab-content" className={mobile ? "min-w-0" : visibleTab === 'travel' ? `profile-page-main col-span-full ${profilePanelClass}` : `profile-page-main ${profilePanelClass}`} role={mobile ? "region" : "tabpanel"}
        aria-label={mobile ? tabs.find(tab=>tab.id===visibleTab)?.label : undefined} aria-labelledby={mobile ? undefined : `visitor-profile-tab-${visibleTab}`}>
    {visibleTab === 'places' && <><ProfileTravelRegions passport={passport}/>{(passport.data?.provinces != null || passport.data?.countries != null) && <ProfileTravelPlaces showMap={false} publicOnly posts={visiblePosts} busy={loading} error={''} more={more} onRetry={retryTimeline} onMore={() => void loadMore()} onOpen={onPostOpen} />}</>}
    {visibleTab === 'travel' && !error && <ProfileJourney key={token+':'+username} owner={false} ready={canShowTimeline} request={request} username={username} passport={passport} feed={{showMap:false,posts:visiblePosts,busy:loading,error:"",more,onRetry:retryTimeline,onMore:()=>void loadMore(),onOpen:onPostOpen}}/>}
    {(visibleTab==='image'||visibleTab==='video') && <section className={profileSubsectionClass} aria-label={trUi(visibleTab==="image"?"common.photos":"common.ui.video")}>{!mobile && <h2>{trUi(visibleTab==="image"?"common.photos":"common.ui.video")}</h2>}<ProfileMediaGallery className="visitor-media-grid" items={media.filter(item=>item.attachment.kind===visibleTab)} emptyText={trUi(visibleTab==="image"?"profile.noSharedPhotos":"profile.noSharedVideos")} postsBusy={loading||!canShowTimeline&&!error} onOpenPost={id=>{const post=visiblePosts.find(post=>post.id===id);if(post)onPostOpen(post)}} />{canShowTimeline&&more && <span className={profileMorePostsWrapClass}><button type="button" className={profileMorePostsClass} disabled={loading} onClick={()=>void loadMore()}>{trUi('profile.loadOlderPosts')}</button></span>}</section>}
    {visibleTab==='about' && <section className={profileSubsectionClass}><h2>{trUi("common.about")}</h2>{profile.bio&&<p>{profile.bio}</p>}{profile.city&&<p><MapPin size={18} aria-hidden="true"/>{trUi('profile.livesInNamed', { name: profile.city })}</p>}{profile.workplace&&<p>{trUi('profile.workNamed', { name: profile.workplace })}</p>}{profile.school&&<p>{trUi('profile.schoolNamed', { name: profile.school })}</p>}<small>{trUi('profile.publicInfoOnly')}</small></section>}
        {visibleTab==='posts' && <div className={mobile ? "contents" : "flex min-w-0 flex-col overflow-hidden rounded-ui-lg border border-border-subtle bg-card"} data-slot="profile-timeline">
      {!mobile && <div className="flex min-h-12 items-center border-b border-border-subtle px-ui-3 py-ui-2"><h2 className="m-0 text-base font-semibold text-foreground">{trUi("feed.post")}</h2></div>}
    {(loading||!canShowTimeline) && visiblePosts.length===0 && !error && <ProfileTimelineSkeleton />}
    <ProfileJourneyFilter journey={journey} empty={!loading && timelinePosts.length===0} />
    <div className={mobile ? "feed zalo-feed visitor-post-feed -mx-ui-4 w-[calc(100%+2*var(--soco-space-4))] border-t-8 border-solid border-background border-x-0 border-b-0" : `${profilePostFeedClass} app-mobile:-mx-ui-3 app-mobile:w-[calc(100%+2*var(--soco-space-3))]`}>{timelinePosts.map(post=><FeedPostCard key={post.id} layout="thread" post={preview(post)} name={currentUser} onAuthorOpen={onUserOpen} onEditPost={onEditPost} taggedNames={taggedNames} apiFetch={request} syncFeedPost={update} removeFeedPost={remove} setNotice={postFeedback} token={token} translationPreferencesLoaded targetLanguage={targetLanguage} setActivePostId={(id)=>{if(id===post.id)onPostOpen(post);else onOpenOriginal?.(id)}} onRepostChanged={onRepostChanged} onShareToChat={onShareToChat} likePreviews={likePreviews} like={like} onReactionUsers={onReactionUsers}/>)}</div>
    {canShowTimeline&&!loading&&!error&&visiblePosts.length===0&&<div className={profileBlankClass}><strong>{trUi('profile.noVisitorPosts')}</strong><p>{trUi('profile.noVisitorPostsHint')}</p></div>}
    {canShowTimeline&&more&&<span className={profileMorePostsWrapClass}><button type="button" className={profileMorePostsClass} disabled={loading} onClick={()=>void loadMore()}>{trUi("profile.olderPosts")}</button></span>}
    {mobile && <ProfileNextPoll social={social} visitorOf={displayName} className="my-ui-4" />}
        </div>}
      </section>
    </div>
   </>}

   {!profile && loading && !error && <ProfileTimelineSkeleton />}
   {error&&<div role="alert" className={`visitor-empty ${profileErrorClass} mx-auto mt-4 mb-0 max-w-265`}><p>{trUi(error)}</p><span className={profileErrorButtonWrapClass}><button type="button" className={profileErrorButtonClass} disabled={loading} onClick={retryTimeline}>{trUi("common.retry")}</button></span></div>}
  </div></div>
 </section>
}