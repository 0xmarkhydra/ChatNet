import { useUiTranslation } from '@/shared/i18n/locale'
import { useId } from 'react'
import ExpandableSidebar from '@/shared/ui/ExpandableSidebar'
import { Bell, Bookmark, BookUser, Compass, MessageCircle, MapPinned, Newspaper, Scan, Search, Settings, ShoppingBag } from 'lucide-react'
import { formatUnreadMessageDescription, UI_MESSAGES, type UIMessageKey } from '../../features/i18n/lib/i18n'
import type { Tab } from '../../shared/types/navigation'
import UserAvatar from '../../shared/ui/UserAvatar'
import { Button } from '../../shared/ui/button'
import { cn } from '../../shared/lib/utils'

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
    <ExpandableSidebar label={t("nav.sidebar")} navLabel={t("nav.sections")}
      items={mainItems.map(item => ({ ...item, keyShortcuts: item.key === 'common.search' ? 'Control+K Meta+K' : undefined, describedBy: unreadDescriptionId }))}
      header={<div className="app-sidebar-brand">
        <span className="app-sidebar-logo"><img src="/soco-mark.svg" alt="" width="40" height="40" /></span>
        <span className="app-sidebar-brand-copy"><strong>Sovo</strong><small>{t("nav.community")}</small></span>
      </div>}
      navDescription={unreadTotal > 0 && <span id={unreadDescriptionId} hidden>{formatUnreadMessageDescription(unreadTotal, t("nav.chatUnread"))}</span>}
      footer={<>
      <div className="app-sidebar-secondary" role="group" aria-label={t("nav.tools")}>
      {onScreenshot && (
        <Button
          type="button"
          variant="ghost"
          className="app-sidebar-link justify-start"
          aria-label={t("nav.screenshotHint")}
          aria-keyshortcuts="Control+Alt+A"
          title={`${t("nav.screenshotHint")} (Ctrl+Alt+A)`}
          disabled={screenshotBusy}
          onClick={onScreenshot}
        >
          <Scan size={22} strokeWidth={1.8} aria-hidden="true" />
          <span>{t("nav.screenshot")}</span>
        </Button>
      )}
        <Button variant="ghost" className={cn('app-sidebar-link justify-start', tab === 'notifications' && 'is-active')} aria-label={t("nav.notifications")} aria-current={tab === 'notifications' ? 'page' : undefined} onClick={() => onNavigate('notifications')}>
          <Bell size={22} strokeWidth={1.8} aria-hidden="true" /><span>{t("nav.notifications")}</span>
          {notificationCount > 0 && <b className="app-sidebar-count">{notificationCount > 99 ? '99+' : notificationCount}</b>}
        </Button>
        <Button variant="ghost" className={cn('app-sidebar-link justify-start', tab === 'feed' && feedSaved && 'is-active')} aria-label={t("nav.saved")} aria-current={tab === 'feed' && feedSaved ? 'page' : undefined} onClick={onSaved}>
          <Bookmark size={22} strokeWidth={1.8} aria-hidden="true" /><span>{t("nav.saved")}</span>
        </Button>
        <Button variant="ghost" className={cn('app-sidebar-link justify-start', settingsActive && 'is-active')} aria-label={t("nav.settings")} aria-current={settingsActive ? 'page' : undefined} onClick={onSettings}>
          <Settings size={22} strokeWidth={1.8} aria-hidden="true" /><span>{t("nav.settings")}</span>
        </Button>
      </div>
      <Button variant="ghost" className={cn('app-sidebar-account justify-start', tab === 'profile' && !settingsActive && 'is-active')} onClick={() => onNavigate('profile')} aria-label={t("nav.profile")} aria-current={tab === 'profile' && !settingsActive ? 'page' : undefined}>
        <UserAvatar username={username} name={displayName} className="app-sidebar-avatar" online />
        <span className="app-sidebar-account-copy"><strong>{displayName}</strong><small>{t("nav.active")}</small></span>
      </Button>
      </>}
    />
  )
}
