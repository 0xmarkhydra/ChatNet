import { useUiTranslation } from '@/shared/i18n/locale'
import { useState, type ReactNode, type RefObject } from 'react'
import { cn } from '@/shared/lib/utils'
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
  stats?: ReactNode
}

export default function ProfileHero({ displayName, username, city, workplace, school, friendCount, coverUrl, fallbackCoverTone, coverAction, avatar, actions, identityNotice, desktopMasthead = false, compact = false, centered = false, bio, headingRef, note, stats }: Props) {
  const trUi = useUiTranslation()
  const [failedCover, setFailedCover] = useState<string>()
  const showCover = coverUrl && coverUrl !== failedCover
  const coverClass = showCover ? 'has-user-cover' : fallbackCoverTone === undefined ? 'has-default-cover' : `has-account-cover avatar-tone-${fallbackCoverTone}`
  const coverBackground = showCover ? 'bg-[image:var(--soco-gradient)]' : fallbackCoverTone === undefined
    ? "bg-[image:linear-gradient(180deg,rgba(13,31,63,.04),rgba(13,31,63,.14)),url('/default-profile-cover.jpg')] bg-cover bg-[position:center_51%]"
    : 'bg-[image:radial-gradient(ellipse_at_90%_0%,rgba(255,255,255,.22),transparent_60%),var(--soco-avatar-gradient)]'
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
          <div className="relative -mt-22 box-border size-45 rounded-full bg-card p-1.25 [&_.profile-presence]:right-auto [&_.profile-presence]:left-ui-2" data-profile-avatar-wrap>{avatar}</div>
          <div className="min-w-0 max-w-full wrap-anywhere">
            <h1 ref={headingRef} tabIndex={-1} dir="auto" className="profile-mobile-name focus:outline-none"><span className="block text-profile-mobile-name leading-tight font-bold text-foreground">{displayName}</span></h1>
            <p className="profile-mobile-handle m-0 mt-ui-1 text-ui-body text-muted-foreground">@{username}</p>
            {!stats && friendCount !== undefined && friendCount > 0 && <p className="profile-mobile-friend-count m-0 mt-ui-1 text-ui-body font-semibold text-foreground">{trUi('profile.heroFriendCount', { count: friendCount })}</p>}
            {bio?.trim() && <p dir="auto" className="profile-mobile-bio m-0 mt-ui-3 text-profile-detail leading-normal text-foreground wrap-anywhere">{bio}</p>}
            {stats}
            {identityNotice}
          </div>
          {actions && <div className="mt-ui-2 grid w-full min-w-0 grid-cols-[minmax(0,1fr)_minmax(0,1.5fr)] gap-ui-2 profile-narrow:grid-cols-1">{actions}</div>}
        </div>
      </section>
    )
  }
  return (
    <section className={cn('profile-page-hero relative mx-auto box-border w-full max-w-265 rounded-b-2xl border border-solid border-border-subtle bg-card p-0 shadow-[0_3px_16px_rgba(30,51,96,.035)]',
      compact && 'profile-page-hero-compact app-mobile:w-[calc(100%-24px)] app-mobile:shrink-0 app-mobile:rounded-[--spacing(4.5)]',
      desktopMasthead && 'profile-hero-masthead app-desktop:max-w-none app-desktop:rounded-none app-desktop:border-0 app-desktop:shadow-none')}>
      <div className={cn('profile-page-cover relative h-75 overflow-hidden rounded-b-[--spacing(3.5)] app-mobile:h-47.5', coverClass, coverBackground,
        compact && 'app-mobile:h-14 app-mobile:rounded-t-[--spacing(4.25)] app-mobile:rounded-b-none',
        desktopMasthead && 'profile-masthead-cover app-desktop:mx-auto app-desktop:h-[clamp(260px,23vw,400px)] app-desktop:max-w-265 app-desktop:rounded-b-ui-md app-desktop:bg-secondary app-desktop:bg-none')}>
        {desktopMasthead && !showCover && <div aria-hidden="true" className="pointer-events-none absolute inset-x-0 bottom-0 h-1/4 bg-gradient-to-t from-black/50 to-transparent" />}
        {showCover && <img className="block size-full object-cover" src={coverUrl} alt={trUi("profile.cover")} draggable={false} onError={() => setFailedCover(coverUrl)} />}
        {coverAction}
      </div>
      <div className={cn('profile-page-hero-bottom relative z-2 grid grid-cols-[auto_minmax(0,1fr)_auto] items-start gap-x-5 gap-y-3 px-8 py-7 profile-below-940:grid-cols-[auto_minmax(0,1fr)]',
        !desktopMasthead && 'app-desktop:profile-below-1200:px-6',
        compact ? 'app-mobile:items-center app-mobile:gap-x-2.5 app-mobile:gap-y-1 app-mobile:px-2.5 app-mobile:pt-2 app-mobile:pb-1.5'
          : 'app-mobile:gap-x-3.5 app-mobile:gap-y-2.5 app-mobile:px-3.5 app-mobile:pt-5 app-mobile:pb-4',
        desktopMasthead && 'profile-masthead-body app-desktop:mx-auto app-desktop:max-w-profile-page app-desktop:gap-x-ui-6 app-desktop:px-ui-4 app-desktop:pt-ui-4 app-desktop:pb-ui-5')}>
        <div className={cn('profile-page-avatar-wrap relative z-2 box-border size-42 rounded-full bg-card p-1.25 shadow-[0_5px_24px_rgba(28,48,88,.10)] profile-below-940:row-span-2 app-mobile:row-auto app-mobile:size-19 app-mobile:p-0.75',
          '[&>.profile-note]:top-[-36px] [&>.profile-note]:right-auto [&>.profile-note]:bottom-auto [&>.profile-note]:left-[-12px] [&>.profile-note]:[transform:none] app-mobile:[&>.profile-note]:top-[-32px] app-mobile:[&>.profile-note]:left-0',
          '[&>.smart-avatar]:box-border [&>.smart-avatar]:size-39.5 [&>.smart-avatar]:text-center [&>.smart-avatar]:text-[length:var(--text-5xl)] [&>.smart-avatar]:leading-none [&>.smart-avatar>.avatar-initials]:size-full app-mobile:[&>.smart-avatar]:size-17.5 app-mobile:[&>.smart-avatar]:text-[length:--spacing(5.5)]',
          compact && 'app-mobile:size-13 app-mobile:self-start app-mobile:p-0.5 app-mobile:[&>.smart-avatar]:size-12 app-mobile:[&>.smart-avatar]:text-[length:--spacing(4.75)] app-mobile:[&>.profile-note]:top-[-58px] app-mobile:[&>.profile-note]:max-w-[min(148px,42vw)] app-mobile:[&_.profile-note-bubble]:min-h-11 app-mobile:[&_.profile-note-bubble]:max-w-full app-mobile:[&_.profile-note-bubble]:rounded-[--spacing(2.5)] app-mobile:[&_.profile-note-bubble]:px-2.25 app-mobile:[&_.profile-note-bubble]:py-1.5 app-mobile:[&_.profile-note-bubble>span]:block app-mobile:[&_.profile-note-bubble>span]:overflow-hidden app-mobile:[&_.profile-note-bubble>span]:text-ellipsis app-mobile:[&_.profile-note-bubble>span]:whitespace-nowrap app-mobile:[&_.profile-note-bubble::after]:hidden',
          desktopMasthead && 'profile-masthead-avatar app-desktop:-mt-16 app-desktop:size-40 app-desktop:p-1.25 app-desktop:shadow-none app-desktop:[&>.smart-avatar]:size-full')}>{note}{avatar}</div>
        <div className={cn('profile-page-identity-text mt-4.25 min-w-0 wrap-anywhere app-mobile:mt-px', compact && 'app-mobile:mt-[-5px]', desktopMasthead && 'profile-masthead-offset app-desktop:mt-0')}>
          <h1 dir="auto" className={desktopMasthead ? "profile-masthead-name wrap-anywhere" : "wrap-anywhere"}>
            <span className={cn('block text-[length:var(--text-3xl)] leading-[1.2] font-[750] tracking-[-0.45px] text-foreground app-mobile:text-[length:--spacing(5.5)]',
              compact && 'app-mobile:text-[length:var(--text-lg)]', desktopMasthead && 'app-desktop:text-[length:--spacing(8)] app-desktop:font-bold')}>{displayName}</span></h1>
          <div className={cn('profile-page-identity-summary', compact && 'app-mobile:flex app-mobile:flex-wrap app-mobile:items-baseline app-mobile:gap-x-2.25 app-mobile:gap-y-0.75')}>
            {!desktopMasthead && <div className={cn('profile-page-identity-meta flex flex-wrap items-center gap-x-2.75 gap-y-1.25 text-[length:var(--text-sm)] leading-normal font-medium text-muted-foreground', compact && 'app-mobile:m-0 app-mobile:text-[length:var(--text-xs)]')}>@{username}</div>}
            {!stats && friendCount !== undefined && friendCount > 0 &&
              <p className={cn('profile-page-friend-summary mx-0 mt-1.25 mb-0 text-[length:var(--text-sm)] font-bold text-foreground', compact && 'app-mobile:m-0 app-mobile:text-[length:var(--text-xs)]')}>{trUi('profile.heroFriendCount', { count: friendCount })}</p>}
          </div>
          {desktopMasthead && bio?.trim() && <p dir="auto" className="m-0 mt-ui-1 text-ui-body font-normal text-foreground wrap-anywhere">{bio}</p>}
          {stats}
          {details.length > 0 && !(stats && desktopMasthead) && <ul role="list" className="profile-page-identity-details mt-1.25 flex list-none flex-wrap gap-x-3 gap-y-1.25 p-0 text-sm leading-[1.45] text-muted-foreground">
            {details.map(({ id, text, label, Icon }) => <li key={id} className="flex min-w-0 max-w-full items-start gap-1.25">
              <Icon size={15} className="mt-0.5 shrink-0" aria-hidden="true" />
              <span className={`min-w-0 break-words ${desktopMasthead ? "app-desktop:font-semibold app-desktop:text-foreground" : ""}`}><span className="sr-only">{label}: </span>{desktopMasthead && id === "city" && text ? <a href={`https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(text)}`} target="_blank" rel="noopener noreferrer" className="text-inherit no-underline hover:underline focus-visible:underline">{text}</a> : text}</span>
            </li>)}
          </ul>}
          {identityNotice}
        </div>
        {actions && <div className={cn('profile-page-hero-actions mt-5.5 flex flex-wrap items-center gap-2.25 profile-below-940:mt-0 app-desktop:profile-below-940:col-start-2 app-desktop:profile-below-1200:max-w-85 app-mobile:col-span-full',
          compact && 'app-mobile:m-0 app-mobile:min-w-0 app-mobile:flex-nowrap app-mobile:justify-between app-mobile:gap-1 app-mobile:border-0 app-mobile:border-t app-mobile:border-solid app-mobile:border-border',
          desktopMasthead && 'profile-masthead-offset app-desktop:mt-ui-1 app-desktop:justify-end')}>{actions}</div>}
      </div>
    </section>
  )
}
