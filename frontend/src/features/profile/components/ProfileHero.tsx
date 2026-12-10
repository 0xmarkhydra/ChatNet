import '../styles/profile-page.css'
import { useUiTranslation } from '@/shared/i18n/locale'
import { useState, type ReactNode, type RefObject } from 'react'
import { BriefcaseBusiness, GraduationCap, MapPin } from 'lucide-react'

type Props = {
  displayName: string
  username: string
  city?: string
  workplace?: string
  school?: string
  friendCount?: number
  coverUrl?: string
  fallbackCoverTone?: number
  coverAction?: ReactNode
  avatar: ReactNode
  actions?: ReactNode
  identityNotice?: ReactNode
  desktopMasthead?: boolean
  compact?: boolean
  centered?: boolean
  bio?: string
  headingRef?: RefObject<HTMLHeadingElement | null>
  note?: ReactNode
}

export default function ProfileHero({ displayName, username, city, workplace, school, friendCount, coverUrl, fallbackCoverTone, coverAction, avatar, actions, identityNotice, desktopMasthead = false, compact = false, centered = false, bio, headingRef, note }: Props) {
  const trUi = useUiTranslation()
  const [failedCover, setFailedCover] = useState<string>()
  const showCover = coverUrl && coverUrl !== failedCover
  const coverClass = showCover ? 'has-user-cover' : fallbackCoverTone === undefined ? 'has-default-cover' : `has-account-cover avatar-tone-${fallbackCoverTone}`
  const details = [
    { id: 'city', text: city?.trim(), label: trUi('profile.placeOfResidence'), Icon: MapPin },
    { id: 'workplace', text: workplace?.trim(), label: trUi('profile.workplace'), Icon: BriefcaseBusiness },
    { id: 'school', text: school?.trim(), label: trUi('profile.school'), Icon: GraduationCap },
  ].filter(detail => detail.text)
  if (centered) {
    return (
      <section className="profile-mobile-full-hero relative mx-auto w-full min-w-0 shrink-0 bg-card">
        <div className={`relative h-62.5 w-full overflow-hidden bg-[image:var(--soco-avatar-gradient)] ${coverClass}`}>
          {showCover && <img className="block size-full object-cover" src={coverUrl} alt={trUi("profile.cover")} draggable={false} onError={() => setFailedCover(coverUrl)} />}
          <div className="absolute inset-x-0 top-28 z-10">{note}</div>
          {coverAction}
        </div>
        <div className="relative -mt-7 grid min-w-0 justify-items-center gap-ui-2 rounded-t-profile-cover bg-card px-ui-4 pb-ui-3 text-center">
          <div className="relative -mt-22 box-border size-45 rounded-full bg-card p-1.25" data-profile-avatar-wrap>{avatar}</div>
          <div className="min-w-0 max-w-full wrap-anywhere">
            <h1 ref={headingRef} tabIndex={-1} dir="auto" className="m-0 profile-mobile-name tracking-[-0.5px] focus:outline-none">{displayName}</h1>
            <p className="m-0 mt-ui-1 profile-mobile-handle">@{username}</p>
            {friendCount !== undefined && friendCount > 0 && <p className="m-0 mt-ui-1 profile-mobile-friend-count">{trUi('profile.heroFriendCount', { count: friendCount })}</p>}
            {bio?.trim() && <p dir="auto" className="m-0 mt-ui-3 profile-mobile-bio wrap-anywhere">{bio}</p>}
            {identityNotice}
          </div>
          {actions && <div className="mt-ui-2 grid w-full min-w-0 grid-cols-[minmax(0,1fr)_minmax(0,1.5fr)] gap-ui-2 profile-narrow:grid-cols-1">{actions}</div>}
        </div>
      </section>
    )
  }
  return (
    <section className={'profile-page-hero' + (compact ? ' profile-page-hero-compact' : '') + (desktopMasthead ? ' profile-hero-masthead' : '')}>
      <div className={`profile-page-cover ${coverClass} ${desktopMasthead ? "profile-masthead-cover" : ""}`}>
        {desktopMasthead && !showCover && <div aria-hidden="true" className="pointer-events-none absolute inset-x-0 bottom-0 h-1/4 bg-gradient-to-t from-black/50 to-transparent" />}
        {showCover && <img src={coverUrl} alt={trUi("profile.cover")} draggable={false} onError={() => setFailedCover(coverUrl)} />}
        {coverAction}
      </div>
      <div className={`profile-page-hero-bottom ${desktopMasthead ? "profile-masthead-body" : ""}`}>
        <div className={`profile-page-avatar-wrap ${desktopMasthead ? "profile-masthead-avatar" : ""}`}>{note}{avatar}</div>
        <div className={`profile-page-identity-text ${desktopMasthead ? "profile-masthead-offset" : ""}`}>
          <h1 dir="auto" className={desktopMasthead ? "profile-masthead-name wrap-anywhere" : "wrap-anywhere"}>{displayName}</h1>
          <div className="profile-page-identity-summary">
            {!desktopMasthead && <div className="profile-page-identity-meta">@{username}</div>}
            {friendCount !== undefined && friendCount > 0 &&
              <p className="profile-page-friend-summary">{trUi('profile.heroFriendCount', { count: friendCount })}</p>}
          </div>
          {desktopMasthead && bio?.trim() && <p dir="auto" className="m-0 mt-ui-1 text-ui-body font-normal text-foreground wrap-anywhere">{bio}</p>}
          {details.length > 0 && <ul role="list" className="profile-page-identity-details mt-1.25 flex list-none flex-wrap gap-x-3 gap-y-1.25 p-0 text-sm leading-[1.45] text-muted-foreground">
            {details.map(({ id, text, label, Icon }) => <li key={id} className="flex min-w-0 max-w-full items-start gap-1.25">
              <Icon size={15} className="mt-0.5 shrink-0" aria-hidden="true" />
              <span className={`min-w-0 break-words ${desktopMasthead ? "app-desktop:font-semibold app-desktop:text-foreground" : ""}`}><span className="sr-only">{label}: </span>{desktopMasthead && id === "city" && text ? <a href={`https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(text)}`} target="_blank" rel="noopener noreferrer" className="text-inherit no-underline hover:underline focus-visible:underline">{text}</a> : text}</span>
            </li>)}
          </ul>}
          {identityNotice}
        </div>
        {actions && <div className={`profile-page-hero-actions ${desktopMasthead ? "profile-masthead-offset app-desktop:justify-end" : ""}`}>{actions}</div>}
      </div>
    </section>
  )
}
