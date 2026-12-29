import { useUiTranslation } from '@/shared/i18n/locale'
import { useId } from 'react'
import ExpandableSidebar, { sidebarActiveClass, sidebarCopyClass, sidebarCountClass, sidebarLabelClass, sidebarLinkClass, sidebarWidthClass } from '@/shared/ui/ExpandableSidebar'
import { Bell, Bookmark, BookUser, Compass, MessageCircle, MapPinned, Newspaper, Scan, Search, Settings, ShoppingBag } from 'lucide-react'
import { formatUnreadMessageDescription, UI_MESSAGES, type UIMessageKey } from '../../features/i18n/lib/i18n'
import type { Tab } from '../../shared/types/navigation'
import UserAvatar from '../../shared/ui/UserAvatar'
import { Button } from '../../shared/ui/button'
import { cn } from '../../shared/lib/utils'
import { withViewTransition } from '../../shared/motion/viewTransition'

type Props = {
  t?: (key: UIMessageKey) => string
  tab: Tab
  section: 'groups' | 'calls' | null
  username: string
  displayName: string
  unreadTotal: number
  notificationCount: number
  feedSaved: boolean
  settingsActive: boolean
  searchActive?: boolean
  onSearch?: () => void
  onNavigate: (tab: Tab) => void
  onSaved: () => void
  onSettings: () => void
  onScreenshot?: () => void
  screenshotBusy?: boolean
}

export default function AppSidebar({
  t = key => UI_MESSAGES[key], tab, section, username, displayName, unreadTotal, notificationCount, feedSaved, settingsActive,
  onNavigate, onSaved, onSettings, onScreenshot, screenshotBusy, searchActive = false, onSearch,
}: Props) {
  const trUi = useUiTranslation()
  const utilityClass = cn(sidebarLinkClass, "h-11 min-h-11")
  const unreadDescriptionId = useId()
  const mainItems = [
    ...(onSearch ? [{ label: t('common.search'), key: 'common.search', Icon: Search, active: searchActive, action: onSearch }] : []),
    { label: t('nav.feed'), key: 'nav.feed', Icon: Newspaper, active: tab === 'feed' && !feedSaved, action: () => onNavigate('feed') },
    { label: t('nav.chat'), key: 'nav.chat', Icon: MessageCircle, active: tab === 'chat' && section === null, action: () => onNavigate('chat'), count: unreadTotal },
    { label: t('nav.desktopDiscover'), key: 'nav.desktopDiscover', Icon: Compass, active: tab === 'discover' && !searchActive, action: () => onNavigate('discover') },
    { label: trUi('profile.travelJourney'), key: 'profile.travelJourney', Icon: MapPinned, active: tab === 'travel', action: () => onNavigate('travel') },
    { label: t('nav.desktopContacts'), key: 'nav.desktopContacts', Icon: BookUser, active: tab === 'contacts', action: () => onNavigate('contacts') },
    { label: t('nav.market'), key: 'nav.market', Icon: ShoppingBag, active: tab === 'market', action: () => onNavigate('market') },
  ]

  return (
    <ExpandableSidebar label={t("nav.sidebar")} navLabel={t("nav.sections")} collapsible={!settingsActive} className="z-180"
      items={mainItems.map(item => ({
        ...item,
        // Changing screens cross-fades the page while the sidebar stays put.
        action: item.key === 'common.search' || item.active ? item.action : () => withViewTransition(item.action, { kind: 'tab' }),
        keyShortcuts: item.key === 'common.search' ? 'Control+K Meta+K' : undefined,
        describedBy: unreadDescriptionId,
      }))}
      header={<div className="app-sidebar-brand mb-5 flex min-h-15.25 w-sidebar-content shrink-0 items-center gap-2.75 px-1 pointer-events-none">
        <span className="app-sidebar-logo grid size-12 shrink-0 place-items-center rounded-sidebar-logo [&>img]:size-9.5 [&>img]:object-contain"><img src="/soco-mark.svg" alt="" width="40" height="40" /></span>
        <span className={cn("app-sidebar-brand-copy flex min-w-0 flex-col", sidebarCopyClass)}><strong className="text-2xl font-extrabold leading-[1.1] tracking-[-.75px]">Sovo</strong><small className="mt-1.25 whitespace-nowrap text-ui-micro text-muted-foreground">{t("nav.community")}</small></span>
      </div>}
      navDescription={unreadTotal > 0 && <span id={unreadDescriptionId} hidden>{formatUnreadMessageDescription(unreadTotal, t("nav.chatUnread"))}</span>}
      footer={<>
      <div className={cn("app-sidebar-secondary my-2.75 mb-3 flex shrink-0 flex-col gap-0.5 border-0 border-t border-solid border-border-subtle pt-3 pointer-events-none", sidebarWidthClass)} role="group" aria-label={t("nav.tools")}>
      {onScreenshot && (
        <Button
          type="button"
          variant="ghost"
          className={utilityClass}
          aria-label={t("nav.screenshotHint")}
          aria-keyshortcuts="Control+Alt+A"
          title={`${t("nav.screenshotHint")} (Ctrl+Alt+A)`}
          disabled={screenshotBusy}
          onClick={onScreenshot}
        >
          <Scan size={22} strokeWidth={1.8} aria-hidden="true" />
          <span className={sidebarLabelClass}>{t("nav.screenshot")}</span>
        </Button>
      )}
        <Button variant="ghost" className={cn(utilityClass, tab === 'notifications' && sidebarActiveClass)} aria-label={t("nav.notifications")} aria-current={tab === 'notifications' ? 'page' : undefined} onClick={() => onNavigate('notifications')}>
          <Bell size={22} strokeWidth={1.8} aria-hidden="true" /><span className={sidebarLabelClass}>{t("nav.notifications")}</span>
          {notificationCount > 0 && <b className={sidebarCountClass}>{notificationCount > 99 ? '99+' : notificationCount}</b>}
        </Button>
        <Button variant="ghost" className={cn(utilityClass, tab === 'feed' && feedSaved && sidebarActiveClass)} aria-label={t("nav.saved")} aria-current={tab === 'feed' && feedSaved ? 'page' : undefined} onClick={onSaved}>
          <Bookmark size={22} strokeWidth={1.8} aria-hidden="true" /><span className={sidebarLabelClass}>{t("nav.saved")}</span>
        </Button>
        <Button variant="ghost" className={cn(utilityClass, settingsActive && sidebarActiveClass)} aria-label={t("nav.settings")} aria-current={settingsActive ? 'page' : undefined} onClick={onSettings}>
          <Settings size={22} strokeWidth={1.8} aria-hidden="true" /><span className={sidebarLabelClass}>{t("nav.settings")}</span>
        </Button>
      </div>
      <Button variant="ghost" className={cn('app-sidebar-account relative box-border h-16.5 min-h-16.5 min-w-0 shrink-0 justify-start gap-2.75 rounded-sidebar-account bg-surface-input px-1.5 py-2 text-start text-foreground hover:bg-accent pointer-events-auto', sidebarWidthClass, tab === 'profile' && !settingsActive && sidebarActiveClass)} onClick={() => onNavigate('profile')} aria-label={t("nav.profile")} aria-current={tab === 'profile' && !settingsActive ? 'page' : undefined}>
        <UserAvatar username={username} name={displayName} className="app-sidebar-avatar relative box-border grid size-10.75 shrink-0 place-items-center overflow-visible rounded-full text-center leading-none [&_.avatar-initials]:grid [&_.avatar-initials]:size-full [&_.avatar-initials]:place-items-center [&_.presence-dot]:absolute [&_.presence-dot]:right-0 [&_.presence-dot]:bottom-0" online />
        <span className={cn("app-sidebar-account-copy absolute left-15 top-4.5 flex w-38.75 min-w-0 flex-col", sidebarCopyClass)}><strong className="max-w-33.75 truncate text-xs font-bold">{displayName}</strong><small className="mt-1 text-ui-fine text-success">{t("nav.active")}</small></span>
      </Button>
      </>}
    />
  )
}