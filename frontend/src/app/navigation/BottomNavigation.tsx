import { useUiTranslation } from '@/shared/i18n/locale'
import { useId, useLayoutEffect, useRef } from 'react'
import { cn } from '../../shared/lib/utils'
import type { Tab } from '../../shared/types/navigation'
import { formatUnreadMessageDescription, type UI_MESSAGES } from '../../features/i18n/lib/i18n'
import UiIcon from '../../shared/ui/UiIcon'
import UserAvatar from '../../shared/ui/UserAvatar'

type Props = {
  tab: Tab
  t: (key: keyof typeof UI_MESSAGES) => string
  switchTab: (tab: Tab) => void
  unreadTotal: number
  username: string
  displayName: string
}

// Keep the dock's visual ownership in Tailwind; legacy shared selectors remain for other surfaces.
const navClass = [
  'bottom-navigation fixed left-[max(var(--soco-space-6),env(safe-area-inset-left))] right-[max(var(--soco-space-6),env(safe-area-inset-right))] bottom-(--bottom-nav-offset) z-(--dock-layer)',
  'box-border hidden h-(--bottom-nav-height) min-h-(--bottom-nav-height) w-auto min-w-0 shrink-0 grid-cols-5 gap-1 rounded-full border border-solid border-white/45 bg-white/32 p-1',
  'shadow-[0_6px_22px_rgba(17,24,39,.12),inset_0_1px_0_rgba(255,255,255,.5)] app-mobile:grid',
  '[@media(prefers-reduced-transparency:reduce)]:bg-white/95',
].join(' ')
const buttonClass = [
  'group relative z-10 flex min-h-11.5 w-full min-w-0 items-center justify-center rounded-full border-0 bg-transparent p-0 shadow-none touch-manipulation [-webkit-tap-highlight-color:transparent]',
  'motion-safe:transition-transform motion-safe:duration-120 motion-safe:active:scale-[.97]',
].join(' ')
const iconClass = [
  'nav-icon relative grid h-7 w-10 min-w-0 place-items-center text-[color:var(--dock-idle-ink)] group-aria-[current=page]:text-[color:var(--dock-active-ink)] [&>svg]:size-5.5 [&>svg]:stroke-[1.7] group-aria-[current=page]:[&>svg]:stroke-[1.9]',
  'motion-safe:transition-[transform,color] motion-safe:duration-[220ms] motion-safe:ease-[cubic-bezier(.215,.61,.355,1)] motion-safe:group-aria-[current=page]:scale-[1.04]',
].join(' ')
const pillClass = [
  'nav-liquid-pill pointer-events-none absolute top-0 left-0 z-0 h-(--pill-h) w-(--pill-w) rounded-full bg-[color:var(--dock-focus-ring)]/16 opacity-0',
  '[transform:translate3d(var(--pill-x,0px),var(--pill-y,0px),0)] will-change-transform motion-safe:[&.is-ready]:transition-[transform,width,height,opacity]',
  'motion-safe:[&.is-ready]:duration-[280ms] motion-safe:[&.is-ready]:ease-[cubic-bezier(.215,.61,.355,1)]',
].join(' ')

export default function BottomNavigation({
  tab,
  t,
  switchTab,
  unreadTotal,
  username,
  displayName,
}: Props) {
  const trUi = useUiTranslation()

  const activeKey = tab
  const unreadDescriptionId = useId()
  const navRef = useRef<HTMLElement>(null)
  const activeButtonRef = useRef<HTMLButtonElement>(null)
  const pillRef = useRef<HTMLSpanElement>(null)

  useLayoutEffect(() => {
    const nav = navRef.current
    const activeButton = activeButtonRef.current
    const pill = pillRef.current
    if (!nav || !pill) return
    if (!activeButton) {
      pill.style.opacity = '0'
      pill.classList.remove('is-ready')
      return
    }

    const measure = () => {
      // Keep the glass indicator inset from the edges of its tab.
      const inset = 2
      const left = activeButton.offsetLeft + inset
      pill.style.setProperty('--pill-x', `${left}px`)
      pill.style.setProperty('--pill-y', `${activeButton.offsetTop + inset / 2}px`)
      pill.style.setProperty('--pill-w', `${activeButton.offsetWidth - inset * 2}px`)
      pill.style.setProperty('--pill-h', `${activeButton.offsetHeight - inset}px`)

      if (!pill.classList.contains('is-ready')) {
        void pill.offsetWidth
        pill.classList.add('is-ready')
      }
      pill.style.opacity = '1'
    }

    measure()
    // ResizeObserver and scroll may fire several times in one frame. Measure
    // after layout once per paint rather than reading layout for every event.
    let pendingFrame: number | null = null
    const update = () => {
      if (pendingFrame !== null) return
      pendingFrame = window.requestAnimationFrame(() => {
        pendingFrame = null
        measure()
      })
    }
    const observer = new ResizeObserver(update)
    observer.observe(nav)
    observer.observe(activeButton)
    nav.addEventListener('scroll', update, { passive: true })
    window.addEventListener('resize', update)

    return () => {
      observer.disconnect()
      nav.removeEventListener('scroll', update)
      window.removeEventListener('resize', update)
      if (pendingFrame !== null) window.cancelAnimationFrame(pendingFrame)
    }
  }, [activeKey])

  return (
    <nav className={navClass} aria-label={trUi("app.mainNav")} ref={navRef}>
      <span ref={pillRef} className={pillClass} aria-hidden="true" />
      <button
        type="button"
        aria-label={t('nav.chat')}
        aria-describedby={unreadTotal > 0 ? unreadDescriptionId : undefined}
        className={cn(buttonClass, tab === 'chat' && 'active')}
        aria-current={tab === 'chat' ? 'page' : undefined}
        ref={tab === 'chat' ? activeButtonRef : undefined}
        onClick={() => switchTab('chat')}
      >
        <span className={iconClass}><UiIcon name="chat" size={25} />{unreadTotal > 0 && <b aria-hidden="true" className="absolute -top-0.5 -right-1.5 box-content grid h-4.5 min-w-4.5 place-items-center rounded-full border-2 border-solid border-white bg-(image:--soco-gradient) px-1 text-ui-micro font-black text-primary-foreground">{unreadTotal > 99 ? '99+' : unreadTotal}</b>}</span>
        <span className="nav-label hidden">{t('nav.chat')}</span>
      </button>
      <button
        type="button"
        aria-label={t('nav.contacts')}
        title={t('nav.contacts')}
        className={cn(buttonClass, tab === 'contacts' && 'active')}
        aria-current={tab === 'contacts' ? 'page' : undefined}
        ref={tab === 'contacts' ? activeButtonRef : undefined}
        onClick={() => switchTab('contacts')}
      >
        <span className={iconClass}><UiIcon name="contacts" size={25} /></span>
        <span className="nav-label hidden">{t('nav.contacts')}</span>
      </button>
      <button
        type="button"
        aria-label={t('nav.discover')}
        title={t('nav.discover')}
        className={cn(buttonClass, tab === 'discover' && 'active')}
        aria-current={tab === 'discover' ? 'page' : undefined}
        ref={tab === 'discover' ? activeButtonRef : undefined}
        onClick={() => switchTab('discover')}
      >
        <span className={iconClass}><UiIcon name="discover" size={25} /></span>
        <span className="nav-label hidden">{t('nav.discover')}</span>
      </button>
      <button
        type="button"
        aria-label={t('nav.feed')}
        title={t('nav.feed')}
        className={cn(buttonClass, tab === 'feed' && 'active')}
        aria-current={tab === 'feed' ? 'page' : undefined}
        ref={tab === 'feed' ? activeButtonRef : undefined}
        onClick={() => switchTab('feed')}
      >
        <span className={iconClass}><UiIcon name="wall" size={25} /></span>
        <span className="nav-label hidden">{t('nav.feed')}</span>
      </button>
      <button
        type="button"
        aria-label={t('nav.profile')}
        title={t('nav.profile')}
        className={cn(buttonClass, tab === 'profile' && 'active')}
        aria-current={tab === 'profile' ? 'page' : undefined}
        ref={tab === 'profile' ? activeButtonRef : undefined}
        onClick={() => switchTab('profile')}
      >
        <span className={iconClass}>
          <span aria-hidden="true"><UserAvatar username={username} name={displayName} className="bottom-nav-avatar size-6.5 text-ui-micro shadow-none group-aria-[current=page]:ring-2 group-aria-[current=page]:ring-[color:var(--dock-active-ink)]" /></span>
        </span>
        <span className="nav-label hidden">{t('nav.profile')}</span>
      </button>
      {unreadTotal > 0 && (
        <span id={unreadDescriptionId} hidden>{formatUnreadMessageDescription(unreadTotal, t('nav.chatUnread'))}</span>
      )}
    </nav>
  )
}