import { useUiTranslation } from '@/shared/i18n/locale'
import { useEffect, useRef, useState, type CSSProperties, type ReactNode } from 'react'
import { Image as ImageIcon, Video } from 'lucide-react'
import type { FriendConnection } from '../../contacts'
import UserAvatar from '../../../shared/ui/UserAvatar'
import type { ProfileMediaItem } from './ProfileMediaGallery'
import type { Companion } from '../api/travelSocialTypes'
import { SIDEBAR_FRIENDS } from '../utils/journeyStops'
import ProfileDetailsCard from './ProfileDetailsCard'
import { profileAsideClass, profileCardTitleClass, profileRecentClass, profileRecentGridClass, profileRecentHeadingClass, profileRecentLinkClass, profileRecentLinkWrapClass, profileRecentTileClass } from './profilePageStyles'

type Props = {
  username: string
  email?: string
  bio?: string
  city?: string
  workplace?: string
  school?: string
  friends: FriendConnection[]
  media: ProfileMediaItem[]
  highlights?: ReactNode
  /** Replaces the plain photo grid when present. */
  photos?: ReactNode
  poll?: ReactNode
  companions?: Companion[]
  onEditProfile: () => void
  onShowMedia: () => void
  onShowFriends: () => void
  onViewFriend: (username: string) => void
  onOpenPost: (postId: number) => void
}

export default function ProfileSidebar({ username, email, bio, city, workplace, school, friends, media, highlights, photos, poll, companions, onEditProfile, onShowMedia, onShowFriends, onViewFriend, onOpenPost }: Props) {
  const trUi = useUiTranslation()
  const aside = useRef<HTMLElement>(null)
  const [stickyTop, setStickyTop] = useState(16)
  useEffect(() => {
    const element = aside.current
    const viewport = element?.closest<HTMLElement>('.profile-page')
    if (!element || !viewport || typeof ResizeObserver === 'undefined') return
    const tabs = viewport.querySelector<HTMLElement>('[data-slot="profile-sticky-tabs"]')
    const measure = () => setStickyTop(Math.min((tabs?.offsetHeight ?? 0) + 12, viewport.clientHeight - element.getBoundingClientRect().height - 12))
    measure()
    const observer = new ResizeObserver(measure)
    observer.observe(element)
    observer.observe(viewport)
    if (tabs) observer.observe(tabs)
    return () => observer.disconnect()
  }, [])
  return (
        <aside ref={aside} className={profileAsideClass} style={{ '--profile-aside-top': `${stickyTop}px` } as CSSProperties} aria-label={trUi("common.ui.profileInfoPhotosFriends")}>
          <ProfileDetailsCard username={username} bio={bio} city={city} workplace={workplace} school={school} grouped friendCount={friends.length}
            hasPrivateEmail={Boolean(email)} onEdit={onEditProfile} />
          {highlights}
          {poll}
          {photos || <section className={profileRecentClass}>
            <div className={profileRecentHeadingClass}><h2 className={profileCardTitleClass}>{trUi("common.photos")}</h2>
              <span className={profileRecentLinkWrapClass}><button type="button" className={profileRecentLinkClass} onClick={onShowMedia}>{trUi('profile.allPhotos')}</button></span>
            </div>
            {media.length > 0
              ? <div className={profileRecentGridClass}>
                {media.slice(0, 9).map(({ postId, attachment, index }) =>
                  <button type="button" className={profileRecentTileClass} key={`${postId}:${attachment.id ?? attachment.storageRef}:${index}`} onClick={() => onOpenPost(postId)} aria-label={trUi("common.ui.openRecentPhotoPost")}>
                    {attachment.kind === 'image' ? <img src={attachment.url} alt={attachment.name || trUi("common.ui.recentPhotos")} loading="lazy" /> :
                      <><video src={attachment.url} muted preload="metadata" playsInline /><Video size={19} aria-hidden="true" /></>}
                  </button>)}
              </div>
              : <div className="profile-page-recent-empty flex min-h-26 flex-col items-center justify-center gap-2.25 text-center text-[length:var(--text-xs)] text-muted-foreground"><ImageIcon size={24} aria-hidden="true" /><span>{trUi('profile.noLoadedPhotos')}</span></div>}
          </section>}
          {friends.length > 0 && (
            <section className={`${profileRecentClass} profile-page-friends-card`}>
              <div className={profileRecentHeadingClass}><h2 className={profileCardTitleClass}>{trUi("contacts.friends")}</h2>
                <span className={profileRecentLinkWrapClass}><button type="button" className={profileRecentLinkClass} onClick={onShowFriends}>{trUi('profile.allFriends')}</button></span>
              </div>
              <ul role="list" className="profile-page-friend-tiles m-0 grid list-none gap-ui-1 p-0">
                {friends.slice(0, SIDEBAR_FRIENDS).map(friend => {
                  const label = friend.displayName || friend.username
                  const companion = companions?.find(item => item.username === friend.username)
                  return (
                    <li key={friend.id} className="min-w-0">
                      <button type="button" className="flex min-h-13 w-full min-w-0 cursor-pointer items-center gap-ui-3 rounded-ui-md border-0 bg-transparent p-0 text-left hover:bg-secondary focus-visible:outline-2 focus-visible:outline-ring" onClick={() => onViewFriend(friend.username)} title={trUi("common.ui.viewProfileNamed", { v1: String(label) })}>
                        <UserAvatar storyStatus="none" username={friend.username} name={label} className="size-11 shrink-0 rounded-full" />
                        <span className="grid min-w-0 flex-1 gap-0.5">
                          <span className="truncate text-ui-body font-semibold text-foreground">{label}</span>
                          <span className="truncate text-ui-label text-muted-foreground">{companion?.trips ? trUi('profile.companionTrips', { count: companion.trips }) : companion?.at ? trUi('profile.journeyAt', { place: companion.at }) : '@' + friend.username}</span>
                        </span>
                      </button>
                    </li>
                  )
                })}
              </ul>
            </section>
          )}
        </aside>
  )
}