import { useUiTranslation, useUiLocale } from '@/shared/i18n/locale'
import { Fragment, useId, useLayoutEffect, useMemo, useRef, useState } from 'react'
import { useScopedState } from '../../../shared/hooks/useScopedState'
import { useSession } from '../../../shared/context/SessionContext'
import { AtSign, Bell, Check, MessageCircle, Settings, UserRoundPlus, Users, X, MapPinned } from 'lucide-react'
import type { FriendConnection } from '../../contacts'
import type { Conversation } from '../../chat'
import type { PostMentionNotification } from '../../feed'
import UserAvatar from '../../../shared/ui/UserAvatar'
import { ConversationAvatar } from '../../chat'
import useSlidingPill from '../../../shared/ui/useSlidingPill'
import { buildNotificationItems, countUnreadNotificationItems, filterNotificationItems, groupNotificationItems, hasNotificationPost, hasNotificationTarget, isUnreadNotificationItem, type NotificationFilter } from '../utils/notification-items'
import { Button } from '@/shared/ui/button'
import { Card } from '@/shared/ui/card'
import { cn } from '@/shared/lib/utils'

type Props = {
  requests: FriendConnection[]
  conversations: Conversation[]
  mentions: PostMentionNotification[]
  onReadMention: (id: number) => void
  onManageMention?: (id: number | null, action: 'read' | 'unread' | 'hide') => Promise<void>
  onOpenMention: (mention: PostMentionNotification) => void
  search: string
  busyFriendIds: Set<number>
  onAccept: (friend: FriendConnection) => void
  onDecline: (friend: FriendConnection) => void
  onOpenConversation: (id: number) => void
  onOpenInvitations: () => void
  onOpenFriend: (username: string) => void
  onSettings: () => void
}

const filters = [['all', 'common.all'], ['unread', 'notifications.unread'], ['mentions', 'notifications.mentions']] as const

const displayDate = (input: string, locale: string) => {
  if (!input) return ''
  const date = new Date(input)
  return Number.isNaN(date.getTime()) ? '' : date.toLocaleDateString(locale, { day: '2-digit', month: '2-digit', year: 'numeric' })
}

export default function NotificationsPage({
  requests, conversations, mentions, onReadMention, onManageMention, onOpenMention, search, busyFriendIds, onAccept, onDecline,
  onOpenConversation, onOpenInvitations, onOpenFriend, onSettings,
}: Props) {
  const trUi = useUiTranslation()
  const locale = useUiLocale()

  const [filter, setFilter] = useState<NotificationFilter>('all')
  const filtersId = useId()
  const panelId = filtersId + '-results'
  const { hostRef: filtersPillSetHost, activeRef: filtersPillSetActive, pillRef: filtersPillSetPill } = useSlidingPill<HTMLDivElement>(filter)
  const { session } = useSession()
  const sessionId = session.sessionId
  const notificationList = useRef<HTMLDivElement>(null)
  const previousNotifications = useRef<{ sessionId: string; keys: Set<string> } | null>(null)
  const [selectedKey, setSelectedKey] = useScopedState<string | null>(session.sessionId, null)
  const notifications = useMemo(() => buildNotificationItems(requests, conversations, mentions, trUi), [requests, conversations, mentions, trUi])

  const filtered = filterNotificationItems(notifications, filter, search)
  const selected = filtered.find(n => n.key === selectedKey) ?? filtered[0] ?? null
  const unseenCount = countUnreadNotificationItems(notifications)
  const grouped = groupNotificationItems(filtered)
  const [managing, setManaging] = useScopedState<boolean>(sessionId, false)
  async function manage(id: number | null, action: 'read' | 'unread' | 'hide') {
    if (!onManageMention || managing) return
    setManaging(true)
    try { await onManageMention(id, action) } finally { setManaging(false) }
  }

  useLayoutEffect(() => {
    const previous = previousNotifications.current
    const keys = new Set(notifications.map(item => item.key))
    previousNotifications.current = { sessionId, keys }
    if (previous?.sessionId !== sessionId || !notificationList.current
      || !window.matchMedia?.('(prefers-reduced-motion: no-preference)').matches) return

    // Compare source keys, not filtered rows, so search and tab changes never replay the entry.
    const rows = notificationList.current.querySelectorAll<HTMLElement>('[data-notification-key]')
    let animated = 0
    for (const row of rows) {
      const key = row.dataset.notificationKey
      if (!key || previous.keys.has(key) || !row.animate) continue
      row.animate([
        { opacity: .45, transform: 'translateY(-6px)' },
        { opacity: 1, transform: 'translateY(0)' },
      ], { duration: 190, delay: animated * 30, easing: 'cubic-bezier(.2,.8,.2,1)' })
      if (++animated === 4) break
    }
  }, [notifications, sessionId])

  const markRead = (key: string) => {
    const item = notifications.find(value => value.key === key)
    if (item?.mention && !item.mention.readAt) onReadMention(item.mention.id)
  }

  const openNotification = (key: string) => {
    const item = notifications.find(value => value.key === key)
    if (!item) return
    setSelectedKey(item.key)
    if (item.mention?.conversationId) { markRead(key); onOpenConversation(item.mention.conversationId) }
    else if (item.mention && hasNotificationTarget(item.mention)) onOpenMention(item.mention)
    else if (item.mention) markRead(key)
    else if (item.conversation) onOpenConversation(item.conversation.id)
    else if (item.friend) onOpenInvitations()
  }

  return <div className="np-screen box-border size-full min-h-0 overflow-auto bg-surface-page px-6.25 pt-5.25 pb-7.25 font-sans text-foreground notifications-medium:p-3.75 app-mobile:h-auto app-mobile:min-h-full app-mobile:p-3" aria-label={trUi("common.ui.notificationsScreen")}>
    <div className="grid min-h-full grid-cols-[minmax(0,1.95fr)_minmax(285px,.96fr)] items-stretch gap-4 notifications-medium:grid-cols-[minmax(0,1.5fr)_minmax(245px,.9fr)] notifications-medium:gap-2.5 app-mobile:grid-cols-[minmax(0,1fr)] app-mobile:gap-3">
      <Card className="flex min-h-0 flex-col border-border-subtle p-5 shadow-ui-sm notifications-medium:p-3.5 app-mobile:min-h-82.5 app-mobile:p-3.75" aria-label={trUi("notifications.new")}>
        <div className="flex flex-wrap items-center justify-between gap-2 mb-4">
          <h2 className="m-0 font-bold text-ui-section">{trUi("notifications.new")}</h2>
          {onManageMention && <button type="button" className="border-0 bg-transparent p-2 text-primary min-h-control-touch disabled:cursor-not-allowed" disabled={managing || !mentions.some(item => !item.readAt)} onClick={() => void manage(null, 'read')}>{trUi("notifications.readAll")}</button>}
        </div>
        <div ref={filtersPillSetHost} className="sliding-pill-host mb-4.5 flex items-center gap-1.75 text-ui-caption notifications-narrow:gap-0.75" role="tablist" aria-label={trUi("common.ui.filterNotifications")}>
          <span ref={filtersPillSetPill} className="sliding-pill rounded-ui-md bg-secondary" aria-hidden="true" />
          {filters.map(([key, label], index) => <button ref={filter === key ? filtersPillSetActive : undefined} type="button" role="tab" key={key}
            id={filtersId + '-' + key} aria-controls={panelId} tabIndex={filter === key ? 0 : -1}
            className={cn('min-w-20.5 rounded-ui-md border-0 bg-transparent px-4 py-2.25 notifications-narrow:min-w-0 notifications-narrow:px-2.5 notifications-narrow:py-2',
              filter === key ? 'text-primary' : 'text-muted-foreground hover:bg-surface-page')}
            aria-selected={filter === key}
            onClick={() => setFilter(key)}
            onKeyDown={event => {
              if (event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return
              const count = filters.length
              const next = event.key === 'Home' ? 0
                : event.key === 'End' ? count - 1
                : event.key === 'ArrowLeft' ? (index + count - 1) % count
                : event.key === 'ArrowRight' ? (index + 1) % count
                : -1
              if (next < 0) return
              event.preventDefault()
              setFilter(filters[next][0])
              event.currentTarget.parentElement?.querySelectorAll<HTMLButtonElement>(':scope > button[role="tab"]')[next]?.focus()
            }}><span className={filter === key ? 'font-[770]' : undefined}>{trUi(label)}</span></button>)}
        </div>
        {/* A single filtered collection keeps its list and scroll position as the active label changes. */}
        <div className="np-notification-list grid min-h-0 content-start gap-2 overflow-auto app-mobile:overflow-visible" ref={notificationList} role="tabpanel" id={panelId}
          aria-labelledby={filtersId + '-' + filter} tabIndex={filtered.length ? undefined : 0}>
          {grouped.map(({day, groups}) => <Fragment key={day}>
            {day && <h3 className="m-0 text-ui-caption font-semibold text-muted-foreground px-3 pt-2">{displayDate(day, locale)}</h3>}
            {groups.map(group => <div key={group[0].key} className="min-w-0">
              {group.length > 1 && <p className="m-0 text-ui-caption font-semibold text-muted-foreground px-3">{trUi("notifications.relatedCount", {count: group.length})}</p>}
              {group.map(item => <div key={item.key} className="flex items-center min-w-0">
                <button type="button" data-notification-key={item.key}
            className={cn('np-notification-row flex min-h-20 w-full min-w-0 flex-1 items-center gap-3.25 rounded-[0.875rem] border-0 p-3 text-left',
              selected?.key === item.key ? 'bg-secondary' : 'bg-transparent hover:bg-surface-page',
              !isUnreadNotificationItem(item) && 'is-read', !isUnreadNotificationItem(item) && selected?.key !== item.key && 'opacity-75')}
            onClick={() => openNotification(item.key)}>
            {(item.kind === 'friend' || item.kind === 'mention') && item.username
              ? <UserAvatar username={item.username} name={item.name} online={false} className="size-12.25 shrink-0 font-black"/>
              : item.conversation ? <ConversationAvatar conversation={item.conversation} className="size-12.25 shrink-0 font-black" />
              : <span className="grid size-12.25 shrink-0 place-items-center rounded-full bg-secondary text-primary"><Users size={21}/></span>}
            <span className="np-notification-copy grid min-w-0 flex-1 gap-1">
              <strong className="truncate text-ui-label text-foreground">{item.name}</strong><span className="truncate text-ui-caption text-muted-foreground">{item.subtitle}</span>
              <small className="text-[0.6875rem] text-muted-foreground/75">{displayDate(item.date, locale)}</small>
            </span>
            <span className="grid w-7 shrink-0 place-items-center text-primary" aria-hidden="true">
              {item.kind === 'friend' ? <UserRoundPlus size={18}/> : item.mention?.tripId ? <MapPinned size={18}/> : item.kind === 'mention' ? <AtSign size={18}/> : <MessageCircle size={18}/>}
            </span>
            {isUnreadNotificationItem(item) && <span className="size-2 shrink-0 rounded-full bg-primary" aria-hidden="true" />}
          </button>
          {item.mention && onManageMention && <details className="shrink-0 relative">
            <summary aria-label={trUi("notifications.manage")} className="cursor-pointer list-none min-h-control-touch min-w-control-touch grid place-items-center">⋯</summary>
            <div className="relative z-10 grid gap-1 p-2 rounded-ui-md bg-card shadow-ui-sm border border-border-subtle">
              <button type="button" className="border-0 bg-transparent p-2 text-primary disabled:cursor-not-allowed" disabled={managing} onClick={() => void manage(item.mention!.id, item.mention!.readAt ? 'unread' : 'read')}>{trUi(item.mention.readAt ? "notifications.markUnread" : "notifications.markSeen")}</button>
              <button type="button" className="border-0 bg-transparent p-2 text-primary disabled:cursor-not-allowed" disabled={managing} onClick={() => void manage(item.mention!.id, 'hide')}>{trUi("notifications.hideItem")}</button>
            </div>
          </details>}
          </div>)}
          </div>)}
          </Fragment>)}
          {!filtered.length && <div className="np-empty grid justify-items-center gap-2.75 px-4.5 py-15.5 text-center text-muted-foreground" role="status">
            <Bell size={27} className="text-primary/60"/>
            <strong className="text-ui-label text-foreground">{filter === 'mentions' ? trUi('notifications.emptyMentions') : filter === 'unread' ? trUi('notifications.emptyUnread') : trUi('notifications.empty')}</strong>
            <p className="m-0 max-w-77.5 text-ui-caption leading-[1.6]">{filter === 'mentions' ? trUi('notifications.emptyMentionHint') : trUi('notifications.emptyHint')}</p>
          </div>}
        </div>
        {filter === 'all' && unseenCount > 0 && <small className="np-unread-hint mt-auto p-3 text-[0.6875rem] text-muted-foreground/80">{trUi('notifications.unseenCount', { count: unseenCount })}</small>}
      </Card>
      <Card asChild className="flex min-h-140 flex-col border-border-subtle p-5 shadow-ui-sm notifications-medium:p-3.5 app-mobile:min-h-90 app-mobile:p-3.75"><aside aria-label={trUi("notifications.info")}>
        <h2 className="m-0 mb-4.5 text-[1.0625rem] font-extrabold leading-[1.4] text-foreground">{trUi("notifications.info")}</h2>
        {selected ? <>
          <div className="np-detail-person flex flex-col items-center gap-2 border-b border-border-subtle px-1 pt-7.5 pb-8.75 text-center app-mobile:pt-3.75 app-mobile:pb-5">
            {(selected.kind === 'friend' || selected.kind === 'mention') && selected.username
              ? <UserAvatar username={selected.username} name={selected.name} online={false} className="size-24.5 shrink-0 font-black app-mobile:size-19.5"/>
              : selected.conversation ? <ConversationAvatar conversation={selected.conversation} className="size-24.5 shrink-0 font-black app-mobile:size-19.5" />
              : <span className="grid size-24.5 shrink-0 place-items-center rounded-full bg-secondary text-primary app-mobile:size-19.5"><Users size={35}/></span>}
            <h3 className="m-0 mt-2 text-[1.0625rem] font-extrabold text-foreground">{selected.name}</h3>
            <p className="m-0 text-ui-caption text-muted-foreground">{selected.subtitle}</p>
          </div>
          <div className="grid gap-3.5 px-0.75 pt-5.25 pb-5 text-ui-caption leading-normal text-muted-foreground [&>p]:m-0 [&_strong]:text-ui-label [&_strong]:text-foreground">
            {selected.mention ? <>
              <p><strong>{selected.subtitle}</strong></p>
              {selected.mention.conversationId ? <p>{trUi("notifications.openConversation")}</p> : selected.mention.tripId ? <p>{trUi("notifications.tripHint")}</p> : hasNotificationPost(selected.mention) && <p>{trUi("notifications.taggedPostHint")}</p>}
            </> : selected.kind === 'friend' && selected.friend ? <>
              <p><strong>@{selected.friend.username}</strong></p>
              <p>{typeof selected.friend.mutualGroups === 'number'
                ? trUi('notifications.mutualGroups', { count: selected.friend.mutualGroups })
                : trUi('notifications.pendingFriend')}</p>
            </> : <>
              <p><strong>{selected.conversation?.type === 'group' ? trUi("chat.groupChat") : trUi('notifications.directChat')}</strong></p>
              <p>{selected.subtitle}</p>
              {selected.conversation?.lastMessage && <p className="rounded-[0.625rem] bg-surface-input p-3 wrap-anywhere">{selected.conversation.lastMessage}</p>}
            </>}
          </div>
          <div className="grid gap-2.25 pt-1.5 pb-5 app-mobile:pb-3">
            {selected.mention ? <>
              {(selected.mention.conversationId || selected.mention.tripId || hasNotificationPost(selected.mention)) && <Button className="np-primary min-h-10.5 w-full whitespace-normal rounded-[0.625rem] px-3 py-2.5" onClick={() => openNotification(selected.key)}>
                {selected.mention.tripId ? <MapPinned size={17}/> : <AtSign size={17}/>}{trUi(selected.mention.tripId ? 'notifications.openTrips' : selected.mention.conversationId ? 'notifications.openConversation' : !selected.mention.kind || selected.mention.kind === 'mention' ? 'notifications.openTaggedPost' : 'common.ui.openPost')}</Button>}
              {!selected.mention.readAt && <Button variant="secondary" className="min-h-10.5 w-full whitespace-normal rounded-[0.625rem] px-3 py-2.5 text-primary"
                onClick={() => onReadMention(selected.mention!.id)}><Check size={17}/>{trUi('notifications.markSeen')}</Button>}
              {selected.username && <button type="button" className="border-0 bg-transparent p-2 text-primary"
                onClick={() => selected.username && onOpenFriend(selected.username)}>{trUi(selected.mention.kind === 'repost' || selected.mention.kind === 'quote' ? 'notifications.posterProfile' : selected.mention.tripId ? 'notifications.senderProfile' : !selected.mention.kind || selected.mention.kind === 'mention' ? 'notifications.taggerProfile' : 'profile.viewProfile')}</button>}
            </> : selected.friend ? <>
              <Button className="np-primary min-h-10.5 w-full whitespace-normal rounded-[0.625rem] px-3 py-2.5" disabled={busyFriendIds.has(selected.friend.id)}
                onClick={() => onAccept(selected.friend!)}><Check size={17}/>{trUi('notifications.acceptRequest')}</Button>
              <Button variant="secondary" className="min-h-10.5 w-full whitespace-normal rounded-[0.625rem] px-3 py-2.5 text-primary" disabled={busyFriendIds.has(selected.friend.id)}
                onClick={() => onDecline(selected.friend!)}><X size={17}/>{trUi("common.decline")}</Button>
              <button type="button" className="border-0 bg-transparent p-2 text-primary" onClick={() => selected.username && onOpenFriend(selected.username)}>{trUi('notifications.senderProfile')}</button>
            </> : selected.conversation ? <>
              <Button className="np-primary min-h-10.5 w-full whitespace-normal rounded-[0.625rem] px-3 py-2.5" onClick={() => onOpenConversation(selected.conversation!.id)}>
                <MessageCircle size={17}/>{trUi('notifications.openConversation')}</Button>
              <p className="np-unread-hint m-0 mt-auto p-3 text-[0.6875rem] text-muted-foreground/80">{trUi('notifications.readMessageHint')}</p>
            </> : null}
          </div>
        </> : <div className="grid flex-1 content-center justify-items-center gap-3 px-3 py-17.5 text-center text-muted-foreground/80"><Bell size={40}/>
          <h3 className="m-0 text-[0.9375rem] text-foreground">{trUi('notifications.selectNotice')}</h3><p className="m-0 text-ui-caption">{trUi('notifications.detailHint')}</p>
        </div>}
        <button type="button" className="mt-auto flex min-h-22.25 w-full items-start gap-3.25 rounded-ui-md border-0 bg-secondary px-3.75 py-4.5 text-left text-primary app-mobile:mt-4" onClick={onSettings}>
          <Settings size={20}/><span className="grid gap-2"><strong className="text-ui-caption text-foreground">{trUi('notifications.manage')}</strong><small className="text-[0.6875rem] leading-[1.55] text-muted-foreground/90">{trUi('notifications.manageHint')}</small></span>
        </button>
        <button type="button" className="border-0 bg-transparent p-2 text-primary mt-2.25 self-start" onClick={onOpenInvitations}>{trUi('notifications.viewRequests')}</button>
      </aside></Card>
    </div>
  </div>
}