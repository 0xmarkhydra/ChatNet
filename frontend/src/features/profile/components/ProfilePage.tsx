import { Link, useInRouterContext } from 'react-router-dom'
import ProfileTravelManager from './ProfileTravelManager'
import TravelOfflineNotice from './TravelOfflineNotice'
import ProfileTravelRegions from './ProfileTravelRegions'
import ProfileCurrentTrip from './ProfileCurrentTrip'
import { useTravelPassport } from '../hooks/useTravelPassport'
import { travelCheckinRevision } from '../utils/travelCheckinRevision'
import type { ProfileRequest } from '../api/profile'
import ProfileTravelCollection from './ProfileTravelCollection'
import ProfileTravelPlaces from './ProfileTravelPlaces'
import { useUiTranslation } from '@/shared/i18n/locale'
import { useMemo, useState, type ReactNode } from 'react'
import { ArrowRight, MapPin, Camera, ChevronDown, Image as ImageIcon, Mail, PencilLine, Plus, RefreshCw, Users, UserRound, Ellipsis } from 'lucide-react'
import type { Post } from '../../feed'
import type { FriendConnection } from '../../contacts'
import ProfileMediaGallery from './ProfileMediaGallery'
import { selectProfileMedia } from '../utils/profileMedia'
import ProfileSidebar from './ProfileSidebar'
import UserAvatar from '../../../shared/ui/UserAvatar'
import PostComposerLauncher from '../../../shared/ui/PostComposerLauncher'
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from '@/shared/ui/dropdown-menu'
import ProfileAvatarMenu from './ProfileAvatarMenu'
import ProfileHero from './ProfileHero'
import ProfileTabs from './ProfileTabs'
import { useProfileContentTabs, type ProfileContentTab } from './profileContentTabs'
import ProfileTimelineSkeleton from './ProfileTimelineSkeleton'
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
  postCards: ReactNode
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

  const inRouter = useInRouterContext()
  const passport = useTravelPassport({ request, username, sessionKey, owner: true, enabled: true, revision: travelCheckinRevision(posts) })
  const [section, setSection] = useState<Section>('posts')
  const acceptedFriends = useMemo(() => friends.filter(friend => friend.status === 'accepted'), [friends])
  const media = useMemo(() => selectProfileMedia(posts), [posts])
  const tabs = useProfileContentTabs({ about: true, friends: true, travel: 'owner' })


  return (
    <div className="profile-page profile-page-desktop" aria-label={trUi("profile.profile")}>
      <ProfileHero desktopMasthead bio={bio} displayName={displayName} username={username} city={city} workplace={workplace} school={school} friendCount={acceptedFriends.length}
        coverUrl={coverSet ? coverUrl : undefined}
        coverAction={<button type="button" className="profile-page-cover-action" onClick={onChangeCover}
          disabled={editBusy} title={trUi("common.ui.changeCover")}><Camera size={17} aria-hidden="true" /><span>{coverSet ? trUi("profile.coverChange") : trUi('profile.addCover')}</span></button>}
        avatar={<>
          {profileNote}
          <ProfileAvatarMenu username={username} displayName={displayName} avatarClassName="profile-page-avatar" cameraBadge
            avatarSet={avatarSet} avatarVersion={avatarVersion} editBusy={editBusy} onChangeAvatar={onChangeAvatar} onViewStory={onViewStory} />
        </>}
        actions={<>
            <Button className="profile-hero-action" onClick={onCreateStory}><Plus size={18} aria-hidden="true" />{trUi('profile.addToStory')}</Button>
            <Button variant="secondary" className="profile-hero-action" onClick={onEditProfile}><PencilLine size={17} aria-hidden="true" />{trUi('profile.editPersonal')}</Button>
            <DropdownMenu>
              <DropdownMenuTrigger asChild>
                <button type="button" className="profile-page-more" aria-label={trUi("common.ui.profileOptions")}><ChevronDown size={19} aria-hidden="true" /></button>
              </DropdownMenuTrigger>
              <DropdownMenuContent align="end">
                <DropdownMenuItem onSelect={onCreatePost}><Plus size={18} aria-hidden="true" />{trUi('profile.newPost')}</DropdownMenuItem>
                <DropdownMenuItem onSelect={() => setSection('image')}><ImageIcon size={18} aria-hidden="true" />{trUi("common.photos")}</DropdownMenuItem>
              </DropdownMenuContent>
            </DropdownMenu>
        </>} />
      <div data-slot="profile-sticky-tabs" className="sticky top-0 z-12 w-full border-0 border-b border-solid border-border-subtle bg-card">
      <ProfileTabs className="app-desktop:relative app-desktop:w-[calc(100%_-_2*var(--soco-space-4))] app-desktop:min-h-14 app-desktop:gap-0 app-desktop:shadow-none app-desktop:px-0" tabs={tabs} active={section} onChange={setSection}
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

      <div className="profile-page-columns app-desktop:box-border app-desktop:w-[calc(100%_-_2*var(--soco-space-4))] app-desktop:px-0 app-desktop:grid-cols-[minmax(0,1fr)_minmax(0,2fr)] app-desktop:gap-ui-3">
        <ProfileSidebar username={username} email={email} bio={bio} city={city} workplace={workplace} school={school} friends={acceptedFriends} media={media.filter(item => item.attachment.kind === "image")}
          highlights={<>{highlights}{(section === 'posts' || section === 'travel') && <ProfileTravelCollection passport={passport} kind="badges" />}</>}
          onEditProfile={onEditProfile} onShowMedia={() => setSection('image')} onShowFriends={() => setSection('friends')}
          onViewFriend={onViewFriend} onOpenPost={onOpenPost} />
        <section className="profile-page-main" aria-label={trUi("profile.profileContent")}>
          <div id="profile-page-tab-content" role="tabpanel" aria-labelledby={`profile-page-tab-${section}`} className="profile-page-panel app-desktop:flex app-desktop:min-w-0 app-desktop:flex-col app-desktop:gap-4">
            {section === 'travel' && <div className="grid min-w-0 gap-ui-4">
              <div className="flex justify-end"><ProfileTravelManager key={sessionKey + ":" + username} sessionKey={sessionKey} request={request} username={username} passport={passport} /></div>
              {passport.stale && <TravelOfflineNotice retry={passport.retry}/>}
              <ProfileCurrentTrip trip={passport.data?.currentTrip} />
              {inRouter&&<Link to="/travel" className="justify-self-end text-ui-label font-semibold text-primary hover:underline">{trUi('profile.travelViewJourney')}</Link>}
              <ProfileTravelRegions passport={passport} />
              <ProfileTravelPlaces showMap={false} posts={posts} busy={postsBusy} error={postsError} more={hasMorePosts} onRetry={onReloadPosts} onMore={onLoadMorePosts} onOpen={post => onOpenPost(post.id)} />
              <ProfileTravelCollection passport={passport} kind="trips" />
            </div>}
            {section === 'posts' && (
              <div className="flex min-w-0 flex-col overflow-hidden rounded-ui-lg border border-border-subtle bg-card" data-slot="profile-timeline">
                <div className="profile-timeline-composer min-w-0">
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
                  <h2>{trUi('feed.post')}</h2>
                  <Button variant="secondary" size="sm" disabled={postsBusy} onClick={onReloadPosts}><RefreshCw size={16} aria-hidden="true" />{trUi('common.refresh')}</Button>
                </div>
                {postsBusy && posts.length === 0 && !pendingPost && !postsError && (
                  <ProfileTimelineSkeleton />
                )}
                {postsError && <div className="profile-page-error" role="alert">{postsError}
                  <button type="button" onClick={onReloadPosts}>{trUi("common.retry")}</button></div>}
                <div className="profile-page-post-feed feed zalo-feed">{postCards}</div>
                {!postsBusy && !postsError && posts.length === 0 && !pendingPost &&
                  <div className="profile-page-blank"><ImageIcon size={30} aria-hidden="true" /><p>{trUi('profile.noOwnPosts')}</p>
                    <button type="button" onClick={onCreatePost}>{trUi("feed.firstPost")}</button></div>}
                {hasMorePosts && <button className="profile-page-more-posts app-desktop:mt-[15px] app-desktop:flex app-desktop:min-h-[42px] app-desktop:w-full app-desktop:cursor-pointer app-desktop:items-center app-desktop:justify-center app-desktop:gap-2 app-desktop:rounded-[11px] app-desktop:border app-desktop:border-[#dde7fa] app-desktop:bg-[#f5f7ff] app-desktop:text-xs app-desktop:font-bold app-desktop:text-[#315fc6]" type="button" onClick={onLoadMorePosts} disabled={postsBusy}>{trUi("profile.olderPosts") + ' '}<ArrowRight size={16} aria-hidden="true" /></button>}
              </div>
            )}
            {(section === 'image' || section === 'video') && (
              <div className="profile-page-subsection">
                <h2>{trUi(section === "image" ? "common.photos" : "common.ui.video")}</h2>
                {postsError && <div className="profile-page-error" role="alert">{postsError}
                  <button type="button" disabled={postsBusy} onClick={onReloadPosts}>{trUi("common.retry")}</button></div>}
                {(!postsError || media.some(item => item.attachment.kind === section)) &&
                  <ProfileMediaGallery items={media.filter(item => item.attachment.kind === section)} emptyText={trUi(section === "image" ? "profile.noLoadedPhotos" : "profile.noLoadedVideos")} postsBusy={postsBusy} onOpenPost={onOpenPost} onCreatePost={onCreatePost} />}
                {hasMorePosts && <button className="profile-page-more-posts app-desktop:mt-[15px] app-desktop:flex app-desktop:min-h-[42px] app-desktop:w-full app-desktop:cursor-pointer app-desktop:items-center app-desktop:justify-center app-desktop:gap-2 app-desktop:rounded-[11px] app-desktop:border app-desktop:border-[#dde7fa] app-desktop:bg-[#f5f7ff] app-desktop:text-xs app-desktop:font-bold app-desktop:text-[#315fc6]" type="button" onClick={onLoadMorePosts} disabled={postsBusy}>{trUi("profile.loadOlderPosts")}</button>}
              </div>
            )}
            {section === 'about' && (
              <div className="profile-page-subsection">
                <h2>{trUi("common.about")}</h2>
                <p>{trUi('profile.accountHint')}</p>
                <div className="profile-page-info-line"><UserRound size={19} aria-hidden="true" /><span>{trUi("profile.displayName")}</span><strong>{displayName}</strong></div>
                <div className="profile-page-info-line"><Users size={19} aria-hidden="true" /><span>{trUi("profile.username")}</span><strong>@{username}</strong></div>
                {bio && <div className="profile-page-info-line"><UserRound size={19} aria-hidden="true" /><span>{trUi("profile.bio")}</span><strong>{bio}</strong></div>}
                {city && <div className="profile-page-info-line"><MapPin size={19} aria-hidden="true" /><span>{trUi("profile.city")}</span><strong>{city}</strong></div>}
                {email && <div className="profile-page-info-line"><Mail size={19} aria-hidden="true" /><span>{trUi('profile.privateEmail')}</span><strong>{email}</strong></div>}
                <button type="button" className="profile-page-info-edit" onClick={onEditProfile}><PencilLine size={17} />{trUi("common.editInfo")}</button>
              </div>
            )}
            {section === 'friends' && (
              <div className="profile-page-subsection">
                <h2>{trUi('profile.yourFriends')}</h2>
                <p>{trUi('profile.friendCount', { count: acceptedFriends.length })}</p>
                <div className="profile-page-friends app-desktop:grid app-desktop:grid-cols-2 app-desktop:gap-2.5">
                  {acceptedFriends.slice(0, 12).map(friend => (
                    <button type="button" key={friend.id} className="profile-page-friend app-desktop:flex app-desktop:min-w-0 app-desktop:cursor-pointer app-desktop:items-center app-desktop:gap-[11px] app-desktop:rounded-xl app-desktop:border app-desktop:border-[#e9edf5] app-desktop:bg-white app-desktop:p-3 app-desktop:text-left app-desktop:hover:bg-[#f6f8ff] app-desktop:[&>svg]:shrink-0 app-desktop:[&>svg]:text-[#9aabc6]"
                      onClick={() => onViewFriend(friend.username)} title={trUi("common.ui.viewProfileNamed", { v1: String(friend.displayName || friend.username) })}>
                      <UserAvatar storyStatus="none" username={friend.username} name={friend.displayName || friend.username} className="profile-page-friend-avatar" online={friend.online} />
                      <span><strong>{friend.displayName || friend.username}</strong><small>@{friend.username}</small></span><ArrowRight size={16} aria-hidden="true" />
                    </button>
                  ))}
                </div>
                {acceptedFriends.length === 0 && <p className="profile-page-hint app-desktop:text-[13px] app-desktop:text-[#8391a9]">{trUi('contacts.emptyDirectory')}</p>}
                <button type="button" className="profile-page-info-edit" onClick={onOpenContacts}>{trUi("contacts.openContacts") + ' '}<ArrowRight size={16} /></button>
              </div>
            )}
          </div>
        </section>
      </div>
    </div>
  )
}