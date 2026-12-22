import { useUiTranslation } from '@/shared/i18n/locale'
import { useEffect, useRef, useState, type CSSProperties, type ReactNode } from 'react'
import { Image as ImageIcon, Video } from 'lucide-react'
import type { FriendConnection } from '../../contacts'
import UserAvatar from '../../../shared/ui/UserAvatar'
import type { ProfileMediaItem } from './ProfileMediaGallery'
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
  onEditProfile: () => void
  onShowMedia: () => void
  onShowFriends: () => void
  onViewFriend: (username: string) => void
  onOpenPost: (postId: number) => void
}

export default function ProfileSidebar({ username, email, bio, city, workplace, school, friends, media, highlights, onEditProfile, onShowMedia, onShowFriends, onViewFriend, onOpenPost }: Props) {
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
          <section className={profileRecentClass}>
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
          </section>
          {friends.length > 0 && (
            <section className={`${profileRecentClass} profile-page-friends-card`}>
              <div className={profileRecentHeadingClass}><h2 className={profileCardTitleClass}>{trUi("contacts.friends")}</h2>
                <span className={profileRecentLinkWrapClass}><button type="button" className={profileRecentLinkClass} onClick={onShowFriends}>{trUi('profile.allFriends')}</button></span>
              </div>
              <p className="profile-page-friends-count mx-0 -mt-2 mb-3.5 text-profile-detail text-muted-foreground">{trUi('profile.friendCount', { count: friends.length })}</p>
              <div className="profile-page-friend-tiles grid grid-cols-3 gap-x-2 gap-y-3">
                {friends.slice(0, 9).map(friend => {
                  const label = friend.displayName || friend.username
                  return (
                    <button type="button" className="min-w-0 cursor-pointer border-0 bg-transparent p-0 text-left" key={friend.id} onClick={() => onViewFriend(friend.username)} title={trUi("common.ui.viewProfileNamed", { v1: String(label) })}>
                      <UserAvatar storyStatus="none" username={friend.username} name={label} className="profile-page-tile-avatar box-border aspect-square h-auto w-full text-center text-[length:--spacing(6.5)] leading-none [--avatar-radius:10px] [&>.avatar-initials]:size-full [&>.avatar-initials]:font-semibold" />
                      <span className="mt-1.5 block overflow-hidden text-[length:--spacing(3.25)] font-semibold text-ellipsis whitespace-nowrap text-foreground">{label}</span>
                    </button>
                  )
                })}
              </div>
            </section>
          )}
        </aside>
  )
}