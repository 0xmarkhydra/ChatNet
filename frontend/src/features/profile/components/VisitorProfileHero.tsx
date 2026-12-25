import { useUiTranslation } from '@/shared/i18n/locale'
import { useEffect, useRef, useState, type ReactNode } from 'react'
import { ChevronDown, MessageCircle, UserPlus, UserMinus, UserCheck } from 'lucide-react'
import UserAvatar, { profileAssetUrl, avatarTone } from '../../../shared/ui/UserAvatar'
import { userLabel } from '../../../shared/utils/userLabel'
import type { FriendSearchResult } from '../../contacts'
import ProfileNote from './ProfileNote'
import ProfileHero from './ProfileHero'
import { profileButtonWrapClass, profilePresenceClass, profilePrimaryClass, profileSecondaryClass } from './profilePageStyles'

export type VisitorProfileData = FriendSearchResult & {
  avatarSet: boolean
  coverSet: boolean
  updatedAt: string
  allowFriendRequests: boolean
  bio?: string
  city?: string
  workplace?: string
  school?: string
  friendCount?: number
}

type Props = {
  mobile?: boolean
  stats?: ReactNode
  profile: VisitorProfileData
  online?: boolean
  relation: string
  friendBusy: number | null
  action: string
  request: (path: string, init?: RequestInit) => Promise<Response>
  onMessage: (username: string) => Promise<void>
  onFriendAction: () => void
  onRemoveFriendAction: () => void
}

export default function VisitorProfileHero({
  profile, stats, mobile = false, online = false, relation, friendBusy, action, request, onMessage, onFriendAction, onRemoveFriendAction,
}: Props) {
  const trUi = useUiTranslation()

  const [menuForUserId, setMenuForUserId] = useState<number | null>(null)
  const friendMenuOpen = relation === 'accepted' && menuForUserId === profile.id
  const friendMenuRef = useRef<HTMLDivElement>(null)
  const friendMenuTrigger = useRef<HTMLButtonElement>(null)

  useEffect(() => {
    if (!friendMenuOpen) return
    const closeOnOutside = (event: PointerEvent) => {
      if (!friendMenuRef.current?.contains(event.target as Node)) setMenuForUserId(null)
    }
    document.addEventListener('pointerdown', closeOnOutside)
    return () => document.removeEventListener('pointerdown', closeOnOutside)
  }, [friendMenuOpen])

  const displayName = userLabel(profile.displayName, profile.username)
  const buttonClass = 'flex min-h-control-touch w-full min-w-0 items-center justify-center gap-ui-1 rounded-ui-md border-0 px-ui-2 text-ui-body font-bold whitespace-normal disabled:opacity-50'
  const primary = mobile ? buttonClass + ' bg-primary text-white' : profilePrimaryClass
  const secondary = mobile ? buttonClass + ' bg-secondary text-foreground' : profileSecondaryClass
  const buttonWrap = mobile ? 'contents' : profileButtonWrapClass
  return <ProfileHero centered={mobile} desktopMasthead={!mobile} bio={profile.bio} fallbackCoverTone={mobile ? avatarTone(displayName) : undefined}
    note={mobile ? <ProfileNote username={profile.username} request={request} refreshKey={relation} /> : undefined} displayName={displayName} username={profile.username} city={profile.city}
    workplace={profile.workplace} school={profile.school} friendCount={profile.friendCount} stats={stats}
    coverUrl={profile.coverSet ? profileAssetUrl(profile.username, 'cover', profile.updatedAt) : undefined}
    avatar={<>
      <UserAvatar username={profile.username} name={displayName} className={mobile ? "profile-hero-avatar profile-visitor-mobile-avatar size-full rounded-full text-5xl font-black [--story-ring-width:5px] [--story-ring-offset:9px]" : "profile-page-avatar profile-hero-avatar rounded-full [--story-ring-width:6px] [--story-ring-offset:11px]"} online={online}
        presenceClassName={profilePresenceClass} />
      {online && <span className="sr-only">{trUi("profile.active")}</span>}
      {!mobile && <ProfileNote username={profile.username} request={request} refreshKey={relation} />}
    </>}
    identityNotice={!profile.allowFriendRequests && relation === 'none' && <small className="profile-page-hint text-[length:--spacing(3.25)] text-muted-foreground">{trUi('profile.friendRequestsDisabled')}</small>}
    actions={<>
          {relation === 'accepted' ? (
            <div className="visitor-friend-menu relative" ref={friendMenuRef}
              onBlur={event => {
                if (!event.currentTarget.contains(event.relatedTarget as Node | null)) setMenuForUserId(null)
              }}
              onKeyDown={event => {
                if (event.key !== 'Escape' || !friendMenuOpen) return
                event.preventDefault()
                event.stopPropagation()
                setMenuForUserId(null)
                friendMenuTrigger.current?.focus()
              }}>
              <span className={buttonWrap}><button ref={friendMenuTrigger} type="button" className={secondary}
                aria-haspopup="menu" aria-expanded={friendMenuOpen} disabled={friendBusy === profile.id}
                onClick={() => setMenuForUserId(current => current === profile.id ? null : profile.id)}>
                <UserCheck size={18} aria-hidden="true" />{trUi("contacts.friends")}<ChevronDown size={16} aria-hidden="true" />
              </button></span>
              {friendMenuOpen && (
                <div className="visitor-friend-popover absolute top-[calc(100%+6px)] left-0 z-10 min-w-45 rounded-xl border border-border bg-card p-1 [box-shadow:var(--soco-shadow)]" role="menu" aria-label={trUi("common.ui.friendOptions")}>
                  <button role="menuitem" type="button" className="flex min-h-11 w-full cursor-pointer items-center gap-2 rounded-lg border-0 bg-transparent px-3 py-0 text-danger hover:bg-[color-mix(in_srgb,var(--soco-danger)_8%,var(--soco-surface))]" disabled={friendBusy === profile.id} onClick={() => {
                    setMenuForUserId(null)
                    onRemoveFriendAction()
                  }}><UserMinus size={18} aria-hidden="true" />{trUi("contacts.unfriend")}</button>
                </div>
              )}
            </div>
          ) : (
            <span className={buttonWrap}><button type="button" className={relation === 'outgoing' ? secondary : primary}
              disabled={friendBusy === profile.id || (!profile.allowFriendRequests && relation === 'none')}
              onClick={onFriendAction}>
              {relation === 'outgoing' ? <UserMinus size={18} aria-hidden="true" /> : relation === 'incoming' ? <UserCheck size={18} aria-hidden="true" /> : <UserPlus size={18} aria-hidden="true" />}
              {action}
            </button></span>
          )}
          <span className={buttonWrap}><button type="button" className={relation === 'accepted' || relation === 'outgoing' ? primary : secondary} onClick={() => void onMessage(profile.username)}>
            <MessageCircle size={18} aria-hidden="true" />{trUi("chat.message")}</button></span>
    </>} />
}