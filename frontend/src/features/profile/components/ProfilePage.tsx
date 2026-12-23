import ProfileJourney from './ProfileJourney'
import ProfileJourneyLine, { ProfileJourneyFilter } from './ProfileJourneyLine'
import ProfileTravelStats from './ProfileTravelStats'
import ProfileTravelManager from './ProfileTravelManager'
import ProfilePlacePhotos, { placePhotoStops } from './ProfilePlacePhotos'
import ProfileNextPoll from './ProfileNextPoll'
import { useProfileJourney } from '../hooks/useProfileJourney'
import { useTravelSocial } from '../hooks/useTravelSocial'
import { useTravelPassport } from '../hooks/useTravelPassport'
import type { ProfileRequest } from '../api/profile'
import { useUiTranslation } from '@/shared/i18n/locale'
import { useMemo, type ReactNode } from 'react'
import { useProfileTabRoute } from '../hooks/useProfileTabRoute'
import { ArrowRight, MapPin, Camera, ChevronDown, Image as ImageIcon, Mail, PencilLine, Plus, RefreshCw, Users, UserRound, Ellipsis } from 'lucide-react'
import type { Post } from '../../feed'
import type { FriendConnection } from '../../contacts'
import ProfileMediaGallery from './ProfileMediaGallery'
import { selectProfileMedia } from '../utils/profileMedia'
import ProfileSidebar from './ProfileSidebar'
import { SIDEBAR_FRIENDS } from '../utils/journeyStops'
import UserAvatar from '../../../shared/ui/UserAvatar'
import PostComposerLauncher from '../../../shared/ui/PostComposerLauncher'
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from '@/shared/ui/dropdown-menu'
import ProfileAvatarMenu from './ProfileAvatarMenu'
import ProfileHero from './ProfileHero'
import ProfileTabs from './ProfileTabs'
import { useProfileContentTabs, type ProfileContentTab } from './profileContentTabs'
import ProfileTimelineSkeleton from './ProfileTimelineSkeleton'
import { profileBlankButtonClass, profileBlankButtonWrapClass, profileBlankClass, profileButtonWrapClass, profileColumnsClass, profileCoverActionClass, profileCoverActionWrapClass, profileErrorButtonClass, profileErrorButtonWrapClass, profileErrorClass, profileInfoEditClass, profileMoreClass, profileMorePostsClass, profileMorePostsWrapClass, profilePanelClass, profilePostFeedClass, profileSubsectionClass } from './profilePageStyles'
import { Button } from '@/shared/ui/button'

type Section = ProfileContentTab

type Props = {
  request?: ProfileRequest
  sessionKey?: string
  highlights?: ReactNode
  username: string
  displayName: string
  email?: string
  bio?: string
  city?: string
  workplace?: string
  school?: string
  coverUrl?: string
  coverSet: boolean
  avatarSet: boolean
  avatarVersion?: string
  editBusy: boolean
  friends: FriendConnection[]
  posts: Post[]
  pendingPost: Post | null
  postsBusy: boolean
  postsError: string
  hasMorePosts: boolean
  postCards: (keep?: (post: Post) => boolean) => ReactNode
  profileNote: ReactNode
  onEditProfile: () => void
  onChangeAvatar: (opener: HTMLButtonElement | null) => void
  onChangeCover: () => void
  onCreatePost: () => void
  onCreateMediaPost: (files: File[]) => void
  onCreateStory: () => void
  onViewStory?: () => void
  onCheckIn: () => void
  composerPending?: boolean
  storyBusy?: boolean
  postDraft?: string
  onReloadPosts: () => void
  onLoadMorePosts: () => void
  onViewFriend: (username: string) => void
  onOpenContacts: () => void
  onOpenPost: (postId: number) => void
}

export default function ProfilePage({
  request, sessionKey, highlights, username, displayName, email, bio, city, workplace, school, coverUrl, coverSet, avatarSet, avatarVersion, editBusy, friends,
  posts, pendingPost, postsBusy, postsError, hasMorePosts, postCards, profileNote,
  onEditProfile, onChangeAvatar, onChangeCover, onCreatePost, onCreateMediaPost, onCreateStory, onViewStory, onCheckIn,
  composerPending = false, storyBusy = false, postDraft = '',
  onReloadPosts, onLoadMorePosts, onViewFriend, onOpenContacts, onOpenPost,
}: Props) {
  const trUi = useUiTranslation()

  const passport = useTravelPassport({ request, username, sessionKey, owner: true, enabled: true, revision: JSON.stringify(posts.map(post => [post.id, post.visibility, post.content, post.publishLocation])) })
  const [section, setSection] = useProfileTabRoute(username)
  const acceptedFriends = useMemo(() => friends.filter(friend => friend.status === 'accepted'), [friends])
  const social = useTravelSocial({ request, username: null, sessionKey, friends: acceptedFriends.slice(0, SIDEBAR_FRIENDS).map(friend => friend.username).join() })
  const journey = useProfileJourney({ request, username, sessionKey, owner: true, passport, posts })
  const media = useMemo(() => selectProfileMedia(posts), [posts])
  const tabs = useProfileContentTabs({ about: true, friends: true, travel: 'owner' })


  return (
    <div className="profile-page profile-page-desktop box-border h-full min-h-0 w-full overflow-x-hidden overflow-y-auto bg-surface-page pb-8.5 text-foreground [scrollbar-gutter:stable] app-mobile:pr-4 app-mobile:pl-7.75 app-desktop:profile-below-1200:px-4.25 profile-below-1200:pb-6.5 motion-reduce:[&_*]:scroll-auto motion-reduce:[&_*]:transition-none" aria-label={trUi("profile.profile")}>
      <ProfileHero desktopMasthead bio={bio} displayName={displayName} username={username} city={city} workplace={workplace} school={school} stats={<ProfileTravelStats passport={passport.data} tripCount={journey.tripCount} friendCount={acceptedFriends.length} />} coverUrl={coverSet ? coverUrl : undefined}
        coverAction={<span className={profileCoverActionWrapClass}><button type="button" className={profileCoverActionClass} onClick={onChangeCover}
          disabled={editBusy} title={trUi("common.ui.changeCover")}><Camera size={17} aria-hidden="true" /><span>{coverSet ? trUi("profile.coverChange") : trUi('profile.addCover')}</span></button></span>}
        avatar={<>
          {profileNote}
          <ProfileAvatarMenu username={username} displayName={displayName} avatarClassName="profile-page-avatar rounded-full" cameraBadge
            avatarSet={avatarSet} avatarVersion={avatarVersion} editBusy={editBusy} onChangeAvatar={onChangeAvatar} onViewStory={onViewStory} />
        </>}
        actions={<span className="contents font-semibold">
            <ProfileTravelManager createOnOpen request={request} username={username} sessionKey={sessionKey} passport={passport} />
            <Button variant="secondary" size="lg" className="profile-hero-action px-ui-4" aria-label={trUi('profile.editPersonal')} onClick={onEditProfile}><PencilLine size={17} aria-hidden="true" />{trUi('common.editLabel')}</Button>
            <DropdownMenu>
              <DropdownMenuTrigger asChild>
                <button type="button" className={profileMoreClass} aria-label={trUi("common.ui.profileOptions")}><ChevronDown size={19} aria-hidden="true" /></button>
              </DropdownMenuTrigger>
              <DropdownMenuContent align="end">
                <DropdownMenuItem onSelect={onCreateStory}><Plus size={18} aria-hidden="true" />{trUi('profile.addToStory')}</DropdownMenuItem>
                <DropdownMenuItem onSelect={onCreatePost}><Plus size={18} aria-hidden="true" />{trUi('profile.newPost')}</DropdownMenuItem>
                <DropdownMenuItem onSelect={() => setSection('image')}><ImageIcon size={18} aria-hidden="true" />{trUi("common.photos")}</DropdownMenuItem>
              </DropdownMenuContent>
            </DropdownMenu>
        </span>} />
      <div className="bg-card">
        <ProfileJourneyLine owner journey={journey} social={social} className="mx-auto box-border w-full max-w-profile-page px-ui-4" onOpenTravel={() => setSection('travel')} onSelect={() => setSection('posts')} onCheckIn={onCheckIn} />
      </div>
      <div data-slot="profile-sticky-tabs" className="sticky top-0 z-12 w-full border-0 border-b border-solid border-border-subtle bg-card">
      <ProfileTabs className="app-desktop:max-w-profile-page app-desktop:relative app-desktop:w-[calc(100%_-_2*var(--soco-space-4))] app-desktop:min-h-14 app-desktop:gap-0 app-desktop:shadow-none app-desktop:px-0" tabs={tabs} active={section} onChange={setSection}
        action={<DropdownMenu>
          <DropdownMenuTrigger asChild>
            <Button variant="secondary" size="icon" className="ml-auto shrink-0" aria-label={trUi("profile.contentOptions")}><Ellipsis size={20} aria-hidden="true" /></Button>
          </DropdownMenuTrigger>
          <DropdownMenuContent align="end">
            <DropdownMenuItem onSelect={onCreatePost}><Plus size={18} aria-hidden="true" />{trUi('profile.newPost')}</DropdownMenuItem>
            <DropdownMenuItem disabled={postsBusy} onSelect={onReloadPosts}><RefreshCw size={17} aria-hidden="true" />{trUi('common.ui.refreshContent')}</DropdownMenuItem>
          </DropdownMenuContent>
        </DropdownMenu>} />
      </div>

      <div className={`${profileColumnsClass} app-desktop:box-border app-desktop:w-[calc(100%_-_2*var(--soco-space-4))] app-desktop:max-w-profile-page app-desktop:px-0`}>
        {section !== 'travel' && <ProfileSidebar username={username} email={email} city={city} workplace={workplace} school={school} friends={acceptedFriends} media={media.filter(item => item.attachment.kind === "image")}
          highlights={highlights} companions={social.data?.companions} poll={<ProfileNextPoll social={social} createTrip={destination => <ProfileTravelManager createOnOpen destination={destination} request={request} username={username} sessionKey={sessionKey} passport={passport} />} />}
          photos={placePhotoStops(journey.stops).length > 0 && <ProfilePlacePhotos stops={journey.stops} complete={!hasMorePosts && !postsBusy} onShowAll={() => setSection('image')} onSelect={id => { journey.select(id); setSection('posts') }} />}
          onEditProfile={onEditProfile} onShowMedia={() => setSection('image')} onShowFriends={() => setSection('friends')}
          onViewFriend={onViewFriend} onOpenPost={onOpenPost} />}
        <section className={section === 'travel' ? "profile-page-main col-span-full min-w-0" : "profile-page-main min-w-0"} aria-label={trUi("profile.profileContent")}>
          <div id="profile-page-tab-content" role="tabpanel" aria-labelledby={`profile-page-tab-${section}`} className={profilePanelClass}>
            {section === 'travel' && <ProfileJourney key={sessionKey+':'+username} owner sessionKey={sessionKey} request={request} username={username} passport={passport} feed={{showMap:false,posts,busy:postsBusy,error:postsError,more:hasMorePosts,onRetry:onReloadPosts,onMore:onLoadMorePosts,onOpen:post=>onOpenPost(post.id)}}/> }
            {section === 'posts' && (
              <div className="flex min-w-0 flex-col overflow-hidden rounded-ui-lg border border-border-subtle bg-card" data-slot="profile-timeline">
                <div className="profile-timeline-composer min-w-0 [&>section]:rounded-none [&>section]:border-0 [&>section]:shadow-none">
                <PostComposerLauncher
                  layout="inline"
                  username={username}
                  displayName={displayName}
                  hasDraft={Boolean(postDraft.trim())}
                  onCreatePost={onCreatePost}
                  onCreateMediaPost={onCreateMediaPost}
                  onCreateStory={onCreateStory}
                  onCheckIn={onCheckIn}
                  pending={composerPending}
                  storyBusy={storyBusy}
                />
                </div>
                <div className="flex min-h-12 items-center justify-between gap-ui-2 border-y border-border-subtle px-ui-3 py-ui-2">
                  <h2 className="text-foreground">{trUi('feed.post')}</h2>
                  <Button variant="secondary" size="sm" disabled={postsBusy} onClick={onReloadPosts}><RefreshCw size={16} aria-hidden="true" />{trUi('common.refresh')}</Button>
                </div>
                {postsBusy && posts.length === 0 && !pendingPost && !postsError && (
                  <ProfileTimelineSkeleton />
                )}
                {postsError && <div className={profileErrorClass} role="alert">{postsError}
                  <span className={profileErrorButtonWrapClass}><button type="button" className={profileErrorButtonClass} onClick={onReloadPosts}>{trUi("common.retry")}</button></span></div>}
                <ProfileJourneyFilter journey={journey} empty={!postsBusy && !posts.some(post => journey.keep?.(post))} />
                <div className={profilePostFeedClass}>{postCards(journey.keep)}</div>
                {!postsBusy && !postsError && posts.length === 0 && !pendingPost &&
                  <div className={profileBlankClass}><ImageIcon size={30} aria-hidden="true" /><p>{trUi('profile.noOwnPosts')}</p>
                    <span className={profileBlankButtonWrapClass}><button type="button" className={profileBlankButtonClass} onClick={onCreatePost}>{trUi("feed.firstPost")}</button></span></div>}
                {hasMorePosts && <span className={profileMorePostsWrapClass}><button className={profileMorePostsClass} type="button" onClick={onLoadMorePosts} disabled={postsBusy}>{trUi("profile.olderPosts") + ' '}<ArrowRight size={16} aria-hidden="true" /></button></span>}
              </div>
            )}
            {(section === 'image' || section === 'video') && (
              <div className={profileSubsectionClass}>
                <h2>{trUi(section === "image" ? "common.photos" : "common.ui.video")}</h2>
                {postsError && <div className={profileErrorClass} role="alert">{postsError}
                  <span className={profileErrorButtonWrapClass}><button type="button" className={profileErrorButtonClass} disabled={postsBusy} onClick={onReloadPosts}>{trUi("common.retry")}</button></span></div>}
                {(!postsError || media.some(item => item.attachment.kind === section)) &&
                  <ProfileMediaGallery items={media.filter(item => item.attachment.kind === section)} emptyText={trUi(section === "image" ? "profile.noLoadedPhotos" : "profile.noLoadedVideos")} postsBusy={postsBusy} onOpenPost={onOpenPost} onCreatePost={onCreatePost} />}
                {hasMorePosts && <span className={profileMorePostsWrapClass}><button className={profileMorePostsClass} type="button" onClick={onLoadMorePosts} disabled={postsBusy}>{trUi("profile.loadOlderPosts")}</button></span>}
              </div>
            )}
            {section === 'about' && (
              <div className={profileSubsectionClass}>
                <h2>{trUi("common.about")}</h2>
                <p>{trUi('profile.accountHint')}</p>
                <div className="profile-page-info-line flex flex-wrap items-center gap-2.75 border-0 border-b border-solid border-border-subtle px-1.5 py-4 text-[length:--spacing(3.25)] text-muted-foreground [&>strong]:ml-auto [&>strong]:max-w-[70%] [&>strong]:min-w-0 [&>strong]:text-right [&>strong]:text-foreground [&>strong]:wrap-anywhere"><UserRound size={19} aria-hidden="true" /><span>{trUi("profile.displayName")}</span><strong>{displayName}</strong></div>
                <div className="profile-page-info-line flex flex-wrap items-center gap-2.75 border-0 border-b border-solid border-border-subtle px-1.5 py-4 text-[length:--spacing(3.25)] text-muted-foreground [&>strong]:ml-auto [&>strong]:max-w-[70%] [&>strong]:min-w-0 [&>strong]:text-right [&>strong]:text-foreground [&>strong]:wrap-anywhere"><Users size={19} aria-hidden="true" /><span>{trUi("profile.username")}</span><strong>@{username}</strong></div>
                {bio && <div className="profile-page-info-line flex flex-wrap items-center gap-2.75 border-0 border-b border-solid border-border-subtle px-1.5 py-4 text-[length:--spacing(3.25)] text-muted-foreground [&>strong]:ml-auto [&>strong]:max-w-[70%] [&>strong]:min-w-0 [&>strong]:text-right [&>strong]:text-foreground [&>strong]:wrap-anywhere"><UserRound size={19} aria-hidden="true" /><span>{trUi("profile.bio")}</span><strong>{bio}</strong></div>}
                {city && <div className="profile-page-info-line flex flex-wrap items-center gap-2.75 border-0 border-b border-solid border-border-subtle px-1.5 py-4 text-[length:--spacing(3.25)] text-muted-foreground [&>strong]:ml-auto [&>strong]:max-w-[70%] [&>strong]:min-w-0 [&>strong]:text-right [&>strong]:text-foreground [&>strong]:wrap-anywhere"><MapPin size={19} aria-hidden="true" /><span>{trUi("profile.city")}</span><strong>{city}</strong></div>}
                {email && <div className="profile-page-info-line flex flex-wrap items-center gap-2.75 border-0 border-b border-solid border-border-subtle px-1.5 py-4 text-[length:--spacing(3.25)] text-muted-foreground [&>strong]:ml-auto [&>strong]:max-w-[70%] [&>strong]:min-w-0 [&>strong]:text-right [&>strong]:text-foreground [&>strong]:wrap-anywhere"><Mail size={19} aria-hidden="true" /><span>{trUi('profile.privateEmail')}</span><strong>{email}</strong></div>}
                <span className={profileButtonWrapClass}><button type="button" className={profileInfoEditClass} onClick={onEditProfile}><PencilLine size={17} />{trUi("common.editInfo")}</button></span>
              </div>
            )}
            {section === 'friends' && (
              <div className={profileSubsectionClass}>
                <h2>{trUi('profile.yourFriends')}</h2>
                <p>{trUi('profile.friendCount', { count: acceptedFriends.length })}</p>
                <div className="profile-page-friends grid grid-cols-2 gap-2.5">
                  {acceptedFriends.slice(0, 12).map(friend => (
                    <button type="button" key={friend.id} className="profile-page-friend flex min-w-0 cursor-pointer items-center gap-2.75 rounded-xl border border-solid border-border-subtle bg-card p-3 text-left hover:bg-secondary [&>span]:flex [&>span]:min-w-0 [&>span]:flex-auto [&>span]:flex-col [&>span]:gap-1 [&>svg]:shrink-0 [&>svg]:text-muted-foreground"
                      onClick={() => onViewFriend(friend.username)} title={trUi("common.ui.viewProfileNamed", { v1: String(friend.displayName || friend.username) })}>
                      <UserAvatar storyStatus="none" username={friend.username} name={friend.displayName || friend.username} className="profile-page-friend-avatar box-border size-11 basis-11 rounded-full text-center leading-none [&>.avatar-initials]:size-full" online={friend.online} />
                      <span><strong className="overflow-hidden text-[length:--spacing(3.25)] text-ellipsis whitespace-nowrap text-foreground">{friend.displayName || friend.username}</strong><small className="overflow-hidden text-[length:--spacing(2.75)] text-ellipsis whitespace-nowrap text-muted-foreground">@{friend.username}</small></span><ArrowRight size={16} aria-hidden="true" />
                    </button>
                  ))}
                </div>
                {acceptedFriends.length === 0 && <p className="profile-page-hint text-[length:--spacing(3.25)] text-muted-foreground">{trUi('contacts.emptyDirectory')}</p>}
                <span className={profileButtonWrapClass}><button type="button" className={profileInfoEditClass} onClick={onOpenContacts}>{trUi("contacts.openContacts") + ' '}<ArrowRight size={16} /></button></span>
              </div>
            )}
          </div>
        </section>
      </div>
    </div>
  )
}