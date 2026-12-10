import '../styles/profile-page.css'
import { useUiTranslation } from '@/shared/i18n/locale'
import { useId, useState, type ReactNode, type RefObject } from 'react'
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

function TravelCover() {
  const sky = useId()
  return <svg viewBox="0 0 1200 300" preserveAspectRatio="xMidYMid slice" className="pointer-events-none absolute inset-0 size-full" aria-hidden="true">
      <defs><linearGradient id={sky} x1="0" y1="0" x2="0" y2="1"><stop offset="0" stopColor="#2B2A8F"/><stop offset=".55" stopColor="#6C4DF0"/><stop offset="1" stopColor="#FF9F7A"/></linearGradient></defs>
      <rect width="1200" height="300" fill={`url(#${sky})`}/>
      <circle cx="860" cy="185" r="96" fill="#FFD9A0" opacity=".22"/>
      <circle cx="860" cy="185" r="54" fill="#FFE2B0"/>
      <g fill="#fff" opacity=".7"><circle cx="90" cy="40" r="1.6"/><circle cx="260" cy="70" r="1.2"/><circle cx="420" cy="30" r="1.6"/><circle cx="560" cy="60" r="1.2"/><circle cx="1010" cy="38" r="1.6"/><circle cx="1130" cy="82" r="1.2"/></g>
      <path d="M120 130 Q380 10 650 92" stroke="#fff" strokeOpacity=".75" strokeWidth="2" strokeDasharray="2 9" strokeLinecap="round" fill="none"/>
      <path d="M650 92l-14-4 3 9 -9 3z" fill="#fff"/>
      <path d="M0 220L140 140 240 200 380 110 520 210 640 150 780 215 1000 130 1120 190 1200 160V300H0z" fill="#4B3FC9" opacity=".6"/>
      <path d="M0 260L180 190 300 245 470 175 620 250 820 185 980 255 1200 200V300H0z" fill="#2E2A8C"/>
      <path d="M0 290L220 245 420 280 700 240 950 285 1200 250V300H0z" fill="#1B1A5E"/>
    </svg>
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
        <div className={`relative h-42.5 w-full overflow-hidden bg-[image:var(--soco-avatar-gradient)] ${coverClass}`}>
          {!showCover && <TravelCover />}
          {showCover && <img className="block size-full object-cover" src={coverUrl} alt={trUi("profile.cover")} draggable={false} onError={() => setFailedCover(coverUrl)} />}
          <div className="absolute inset-x-0 top-12 z-10">{note}</div>
          {coverAction}
        </div>
        <div className="relative -mt-7 grid min-w-0 justify-items-center gap-ui-2 rounded-t-profile-cover bg-card px-ui-4 pb-ui-3 text-center">
          <div className="relative -mt-12 box-border size-24 rounded-full bg-card p-1.25" data-profile-avatar-wrap>{avatar}</div>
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
      <div className={`profile-page-cover relative ${coverClass} ${desktopMasthead ? "profile-masthead-cover" : ""}`}>
        {!showCover && <TravelCover />}
        {desktopMasthead && !showCover && <div aria-hidden="true" className="pointer-events-none absolute inset-x-0 bottom-0 h-1/4 bg-gradient-to-t from-black/50 to-transparent" />}
        {showCover && <img src={coverUrl} alt={trUi("profile.cover")} draggable={false} onError={() => setFailedCover(coverUrl)} />}
        {desktopMasthead ? <div className="absolute inset-x-0 bottom-12">{coverAction}</div> : coverAction}
      </div>
      <div className={`profile-page-hero-bottom ${desktopMasthead ? "profile-masthead-body app-desktop:relative app-desktop:-mt-11 app-desktop:rounded-profile-cover app-desktop:border app-desktop:border-border-subtle app-desktop:bg-card app-desktop:shadow-ui-sm" : ""}`}>
        <div className={`profile-page-avatar-wrap ${desktopMasthead ? "profile-masthead-avatar app-desktop:-mt-19 app-desktop:rounded-full app-desktop:border-6 app-desktop:border-card app-desktop:bg-card" : ""}`}>{note}{avatar}</div>
        <div className={`profile-page-identity-text ${desktopMasthead ? "profile-masthead-offset" : ""}`}>
          <h1 dir="auto" className={desktopMasthead ? "profile-masthead-name wrap-anywhere" : "wrap-anywhere"}>{displayName}</h1>
          <div className="profile-page-identity-summary">
            <div className="profile-page-identity-meta">@{username}</div>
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