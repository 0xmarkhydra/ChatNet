import ProfileTravelPlaces from './ProfileTravelPlaces'
import ProfileCurrentTrip from './ProfileCurrentTrip'
import { useTravelPassport } from '../hooks/useTravelPassport'
import ProfileTravelRegions from './ProfileTravelRegions'
import ProfileTravelCollection from './ProfileTravelCollection'
import { TravelCollections } from './TravelResources'
import JourneyNotes from './JourneyNotes'
import { useUiTranslation } from '@/shared/i18n/locale'
import { StoryHighlights } from '../../feed'
import VisitorProfileHero from './VisitorProfileHero'
import ProfileTabs, { ProfileMobileTabs } from './ProfileTabs'
import ProfileMediaGallery from './ProfileMediaGallery'
import { selectProfileMedia } from '../utils/profileMedia'
import ProfileTimelineSkeleton from './ProfileTimelineSkeleton'
import ProfileDetailsCard from './ProfileDetailsCard'
import { useEffect, useRef, useState, type CSSProperties } from 'react'
import { MapPin } from 'lucide-react'
import { FeedPostCard } from '../../feed'
import type { Post } from '../../feed'
import type { FriendSearchResult } from '../../contacts'
import '../styles/visitor-profile.css'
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
 const passport = useTravelPassport({ request, username, sessionKey: token, owner: false, enabled: Boolean(profile) && canShowTimeline && !error, revision: JSON.stringify([relation, visiblePosts.map(post => [post.id, post.visibility, post.content, post.publishLocation])]) })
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
 return <section className={mobile ? "visitor-profile visitor-profile-mobile flex-1 min-h-0 min-w-0 font-sans text-foreground" : "visitor-profile flex-1 min-h-0 min-w-0"} aria-label={trUi("common.ui.userProfile")}>
  <div className="visitor-scroll" ref={scroller}><div className="visitor-content">
   {profile&&<>
    <VisitorProfileHero
      profile={profile}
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
    {mobile ? <ProfileMobileTabs tabs={tabs} active={visibleTab} onChange={setActiveTab} /> : <ProfileTabs idPrefix="visitor-profile" tabs={tabs} active={visibleTab} onChange={setActiveTab} className="app-desktop:min-h-14 app-desktop:gap-0 app-desktop:px-0 app-desktop:shadow-none" />}
    <div className={mobile ? "grid min-w-0 gap-ui-4 px-ui-4" : "profile-page-columns app-desktop:grid-cols-[minmax(0,1fr)_minmax(0,2fr)] app-desktop:gap-ui-3"}>
      {(!mobile || visibleTab==='posts' || visibleTab==='travel') && <aside ref={sidebar} className={mobile ? "grid min-w-0 gap-ui-6 py-ui-2" : "profile-page-aside"} style={{'--profile-aside-top':sidebarTop+'px'} as CSSProperties}>
        <ProfileDetailsCard username={profile.username} bio={mobile ? undefined : profile.bio} city={profile.city} workplace={mobile ? profile.workplace : undefined} school={mobile ? profile.school : undefined} iconEdit={mobile} />
        {!mobile && (visibleTab === 'travel' || visibleTab === 'posts') && <ProfileTravelCollection passport={passport} kind="badges" />}
        <StoryHighlights key={profile.username} request={request} username={profile.username} className={mobile ? undefined : "profile-page-about"} mobileProfile={mobile} />
        {!mobile && media.some(item=>item.attachment.kind==='image')&&<section className="profile-page-recent"><div className="profile-page-recent-heading"><h2>{trUi("common.photos")}</h2><button type="button" onClick={()=>setActiveTab('image')}>{trUi("common.seeAll")}</button></div><div className="profile-page-recent-grid">{media.filter(item=>item.attachment.kind==='image').slice(0,5).map(({postId,attachment,index})=><button type="button" key={`${postId}:${attachment.id??attachment.storageRef}:${index}`} aria-label={trUi("common.ui.viewPostPhoto")} onClick={()=>setActiveTab('image')}><img src={attachment.url} alt={attachment.name||trUi("feed.postPhoto")} loading="lazy"/></button>)}</div></section>}
      </aside>}
      <section id="visitor-profile-tab-content" className={mobile ? "min-w-0" : "profile-page-main profile-page-panel"} role={mobile ? "region" : "tabpanel"}
        aria-label={mobile ? tabs.find(tab=>tab.id===visibleTab)?.label : undefined} aria-labelledby={mobile ? undefined : `visitor-profile-tab-${visibleTab}`}>
    {(visibleTab==='travel' || visibleTab==='places') && <ProfileTravelRegions passport={passport} />}
    {visibleTab === 'travel' && <ProfileCurrentTrip trip={passport.data?.currentTrip} />}
    {(visibleTab === 'travel' || visibleTab === 'places') && (passport.data?.provinces != null || passport.data?.countries != null) && <ProfileTravelPlaces showMap={false} publicOnly posts={visiblePosts} busy={loading} error={''} more={more} onRetry={retryTimeline} onMore={() => void loadMore()} onOpen={onPostOpen} />}
    {visibleTab === 'travel' && <ProfileTravelCollection passport={passport} kind="trips" />}
    {visibleTab === 'travel' && canShowTimeline && !error && <JourneyNotes key={'notes:'+token+':'+username} request={request} username={username} readOnly />}
    {visibleTab === 'travel' && canShowTimeline && !error && <TravelCollections key={token + ':' + username} request={request} username={username} readOnly />}
    {mobile && visibleTab === 'travel' && <ProfileTravelCollection passport={passport} kind="badges" />}
    {(visibleTab==='image'||visibleTab==='video') && <section className="profile-page-subsection" aria-label={trUi(visibleTab==="image"?"common.photos":"common.ui.video")}>{!mobile && <h2>{trUi(visibleTab==="image"?"common.photos":"common.ui.video")}</h2>}<ProfileMediaGallery className="visitor-media-grid" items={media.filter(item=>item.attachment.kind===visibleTab)} emptyText={trUi(visibleTab==="image"?"profile.noSharedPhotos":"profile.noSharedVideos")} postsBusy={loading||!canShowTimeline&&!error} onOpenPost={id=>{const post=visiblePosts.find(post=>post.id===id);if(post)onPostOpen(post)}} />{canShowTimeline&&more && <button type="button" className="profile-page-more-posts" disabled={loading} onClick={()=>void loadMore()}>{trUi('profile.loadOlderPosts')}</button>}</section>}
    {visibleTab==='about' && <section className="profile-page-subsection"><h2>{trUi("common.about")}</h2>{profile.bio&&<p>{profile.bio}</p>}{profile.city&&<p><MapPin size={18} aria-hidden="true"/>{trUi('profile.livesInNamed', { name: profile.city })}</p>}{profile.workplace&&<p>{trUi('profile.workNamed', { name: profile.workplace })}</p>}{profile.school&&<p>{trUi('profile.schoolNamed', { name: profile.school })}</p>}<small>{trUi('profile.publicInfoOnly')}</small></section>}
        {visibleTab==='posts' && <div className={mobile ? "contents" : "flex min-w-0 flex-col overflow-hidden rounded-ui-lg border border-border-subtle bg-card"} data-slot="profile-timeline">
      {!mobile && <div className="flex min-h-12 items-center border-b border-border-subtle px-ui-3 py-ui-2"><h2 className="m-0 text-base font-semibold text-foreground">{trUi("feed.post")}</h2></div>}
    {(loading||!canShowTimeline) && visiblePosts.length===0 && !error && <ProfileTimelineSkeleton />}
    <div className={mobile ? "feed zalo-feed visitor-post-feed border-t-8 border-solid border-background border-x-0 border-b-0" : "profile-page-post-feed feed zalo-feed"}>{visiblePosts.map(post=><FeedPostCard key={post.id} layout="thread" post={preview(post)} name={currentUser} onAuthorOpen={onUserOpen} onEditPost={onEditPost} taggedNames={taggedNames} apiFetch={request} syncFeedPost={update} removeFeedPost={remove} setNotice={postFeedback} token={token} translationPreferencesLoaded targetLanguage={targetLanguage} setActivePostId={(id)=>{if(id===post.id)onPostOpen(post);else onOpenOriginal?.(id)}} onRepostChanged={onRepostChanged} onShareToChat={onShareToChat} likePreviews={likePreviews} like={like} onReactionUsers={onReactionUsers}/>)}</div>
    {canShowTimeline&&!loading&&!error&&visiblePosts.length===0&&<div className="profile-page-blank"><strong>{trUi('profile.noVisitorPosts')}</strong><p>{trUi('profile.noVisitorPostsHint')}</p></div>}
    {canShowTimeline&&more&&<button type="button" className="profile-page-more-posts" disabled={loading} onClick={()=>void loadMore()}>{trUi("profile.olderPosts")}</button>}
        </div>}
      </section>
    </div>
   </>}

   {!profile && loading && !error && <ProfileTimelineSkeleton />}
   {error&&<div role="alert" className="visitor-empty profile-page-error"><p>{trUi(error)}</p><button type="button" disabled={loading} onClick={retryTimeline}>{trUi("common.retry")}</button></div>}
  </div></div>
 </section>
}