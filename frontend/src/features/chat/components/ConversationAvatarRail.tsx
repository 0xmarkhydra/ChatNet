import { useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { conversationPreview } from '../utils/conversationPreview'
import { inboxTopicLabel } from '../utils/groupChannels'
import { useEffect, useRef } from 'react'
import type { ReactNode, MouseEvent, PointerEvent } from 'react'
import { Ellipsis, Pin } from 'lucide-react'
import ConversationRailStatus from './ConversationRailStatus'
import ConversationRailEmpty from './ConversationRailEmpty'
import ConversationRailMenu from './ConversationRailMenu'
import { Search, RefreshCw } from 'lucide-react'
import ConversationAvatar from './ConversationAvatar'
import { formatConversationTime } from '../../../shared/utils/format'
import type { Conversation } from '../types'
import { orderedFolderKeys, type FolderKey } from '../hooks/useConversationCategories'
import '../styles/conversation-avatar-rail.css'
import '../styles/conversation-rail-top.css'

export type ConversationRailProps = {
  conversations: Conversation[]
  selectedId: number | null
  expanded: boolean
  /** Keep the rail search/rows stable while the shared splitter moves. */
  keepDetailsMounted?: boolean
  headerControls?: boolean
  onSelect: (conversation: Conversation) => void
  onPrefetch?: (conversation: Conversation) => void
  onCreate: () => void
  onSearchCompact: () => void
  onCollapse: () => void
  hasMore: boolean
  loadingMore: boolean
  onLoadMore: () => Promise<void>
  loadError: string
  onRetry: () => Promise<void>
  searchValue: string
  onSearchChange: (next: string) => void
  categoryControls: ReactNode
  filter: "all" | "unread" | "groups"
  onFilterChange: (filter: "all" | "unread" | "groups") => void
  categories: { id: number; name: string; color: string }[]
  folderOrder?: readonly FolderKey[]
  selectedCategory?: number | null
  onCategoryChange?: (id: number | null) => void
  currentUserId?: number
  totalUnread?: number
  visibleConversationIds: readonly number[]
  onEntryContextMenu: (conversation: Conversation, event: MouseEvent<HTMLButtonElement>) => void
  onEntryPointerDown: (conversation: Conversation, event: PointerEvent<HTMLButtonElement>) => void
  onEntryPointerMove: (event: PointerEvent<HTMLButtonElement>) => void
  onEntryPointerEnd: () => void
}

/** Shared desktop and mobile rail; retain platform-specific layout classes and mounting behavior. */
export default function ConversationAvatarRail({
  conversations, selectedId, expanded, keepDetailsMounted = false, headerControls = false, onSelect, onPrefetch, onCreate, onSearchCompact, onCollapse,
  hasMore, loadingMore, onLoadMore, loadError, onRetry, searchValue, onSearchChange, categoryControls, filter, onFilterChange, categories, folderOrder, visibleConversationIds, selectedCategory, onCategoryChange, currentUserId, totalUnread,
  onEntryContextMenu, onEntryPointerDown, onEntryPointerMove, onEntryPointerEnd, desktop = false,
}: ConversationRailProps & { desktop?: boolean }) {
  const trUi = useUiTranslation()
  const uiLocale = useUiLocale()

  const prefix = desktop ? 'desktop-conversation-rail' : 'conversation-avatar-rail'
  const showDetails = expanded || keepDetailsMounted
  const headerOwnsControls = !desktop && (headerControls || selectedId === null)
  const showFolderTabs = Boolean(onCategoryChange && (expanded || headerOwnsControls && !keepDetailsMounted))
  const folderStrip = useRef<HTMLDivElement>(null)
  const folderDrag = useRef<{ pointerId: number; x: number; scrollLeft: number; moved: boolean } | null>(null)
  const suppressFolderClick = useRef(false)

  useEffect(() => {
    const strip = folderStrip.current
    if (!showFolderTabs || !strip) return
    // A conventional mouse wheel has only a vertical axis. Translate it
    // while the folder strip can move; let normal wheel events escape at ends.
    const onWheel = (event: WheelEvent) => {
      if (event.ctrlKey || event.shiftKey || Math.abs(event.deltaX) >= Math.abs(event.deltaY)) return
      const scale = event.deltaMode === 1 ? 16 : event.deltaMode === 2 ? strip.clientWidth : 1
      const before = strip.scrollLeft
      strip.scrollLeft += event.deltaY * scale
      if (strip.scrollLeft !== before && event.cancelable) event.preventDefault()
    }
    strip.addEventListener('wheel', onWheel, { passive: false })
    return () => strip.removeEventListener('wheel', onWheel)
  }, [showFolderTabs])

  function startFolderDrag(event: PointerEvent<HTMLDivElement>) {
    suppressFolderClick.current = false
    const strip = event.currentTarget
    if (event.pointerType !== 'mouse' || event.button !== 0 || strip.scrollWidth <= strip.clientWidth) return
    folderDrag.current = { pointerId: event.pointerId, x: event.clientX, scrollLeft: strip.scrollLeft, moved: false }
  }
  function moveFolderDrag(event: PointerEvent<HTMLDivElement>) {
    const drag = folderDrag.current
    if (!drag || drag.pointerId !== event.pointerId) return
    const dx = event.clientX - drag.x
    if (!drag.moved && Math.abs(dx) < 6) return
    const strip = event.currentTarget
    if (!drag.moved) {
      drag.moved = true
      suppressFolderClick.current = true
      strip.setPointerCapture(event.pointerId)
      strip.dataset.dragging = 'true'
    }
    strip.scrollLeft = drag.scrollLeft - dx
    event.preventDefault()
  }
  function endFolderDrag(event: PointerEvent<HTMLDivElement>) {
    const drag = folderDrag.current
    if (!drag || drag.pointerId !== event.pointerId) return
    folderDrag.current = null
    const strip = event.currentTarget
    delete strip.dataset.dragging
    if (strip.hasPointerCapture(event.pointerId)) strip.releasePointerCapture(event.pointerId)
  }

  const emptyKind = searchValue.trim() ? 'search' : selectedCategory != null ? 'folder' : filter
  const visibleIds = new Set(visibleConversationIds)
  const items = (expanded || headerOwnsControls && !keepDetailsMounted) ? conversations.filter(conversation => visibleIds.has(conversation.id)) : conversations
  return (
    <nav className={`${prefix}${expanded ? ' is-expanded' : ''}${keepDetailsMounted ? ' is-revealing' : ''}`}
      aria-label={desktop ? trUi("common.ui.avatarRail") : trUi("chat.conversation")} data-expanded={expanded}>
      {!headerOwnsControls && <><div className={`${prefix}-top`}>
      <div className={`${prefix}-top-actions`}>
        <ConversationRailMenu categoryControls={categoryControls} filter={filter} onFilterChange={onFilterChange} expanded={expanded}
          onCreate={onCreate} onExpand={onSearchCompact} onCollapse={onCollapse} />
        {(desktop || showDetails) && <div className={`${prefix}-search-area`}>
          <div className={`${prefix}-search-line`}>
            <label className={`${prefix}-search-field`}>
              <Search size={16} aria-hidden="true" />
              <input aria-label={trUi("common.ui.findInChats")} type="search"
                value={searchValue} onChange={event => onSearchChange(event.target.value)}
                placeholder={trUi("chat.searchConversations")} />
            </label>
          </div>
        </div>}
      </div>
    </div>
    <div className={`${prefix}-divider`} aria-hidden="true" /></>}
      {showFolderTabs && onCategoryChange && <div ref={folderStrip} className="chat-inbox-folder-tabs" role="group" aria-label={trUi('chat.categories')}
        onPointerDown={startFolderDrag} onPointerMove={moveFolderDrag}
        onPointerUp={endFolderDrag} onPointerCancel={endFolderDrag} onLostPointerCapture={endFolderDrag}
        onPointerLeave={event => { if (!event.currentTarget.hasPointerCapture(event.pointerId)) endFolderDrag(event) }}
        onClickCapture={event => {
          if (event.detail > 0 && suppressFolderClick.current) {
            suppressFolderClick.current = false
            event.preventDefault()
            event.stopPropagation()
          }
        }}>
        {orderedFolderKeys(folderOrder ?? [], categories).map(key => {
          const category = key.startsWith('category:') ? categories.find(item => key === `category:${item.id}`) : undefined
          const nextFilter = key === 'groups' || key === 'unread' ? key : 'all'
          const name = category?.name ?? trUi(key === 'groups' ? 'chat.folderGroups' : key === 'unread' ? 'chat.folderUnread' : 'common.all')
          const active = (selectedCategory ?? null) === (category?.id ?? null) && filter === nextFilter
          return <button type="button" key={key} data-folder-key={key} aria-pressed={active}
            onClick={() => { onFilterChange(nextFilter); onCategoryChange(category?.id ?? null) }}>
            {name}{(key === 'all' || key === 'unread') && Boolean(totalUnread) && <span className="chat-folder-unread">{totalUnread! > 999 ? '999+' : totalUnread}</span>}
          </button>
        })}
      </div>}
      <div className={desktop ? "desktop-conversation-rail-scroller" : "conversation-avatar-rail-scroll"} onScroll={event => {
      const { scrollTop, scrollHeight, clientHeight } = event.currentTarget
      if (hasMore && !loadingMore && scrollHeight - scrollTop - clientHeight < 100) void onLoadMore()
    }}>
        {items.map(conversation => {
          const category = categories.find(item => item.id === conversation.categoryId)
          const unreadLabel = conversation.unreadCount || '•'
          const hasUnread = conversation.unreadCount > 0 || conversation.manualUnread
          const entryClass = desktop ? 'desktop-conversation-rail-entry' : 'conversation-avatar-rail-item'
          const entry = <button type="button" key={conversation.id}
            className={`${entryClass}${selectedId === conversation.id ? ' selected' : ''}${conversation.hasTopics ? ' has-topics' : ''}${conversation.muted ? ' is-muted' : ''}`}
            aria-label={trUi("common.ui.openNamed", { v1: trUi(conversation.type === 'group' ? 'chat.group' : desktop ? 'chat.messages' : 'chat.conversation'), v2: String(conversation.name), v3: String(conversation.unreadCount ? `, ${trUi('common.ui.unreadCount', { v1: conversation.unreadCount })}` : conversation.manualUnread ? ', ' + trUi('chat.manualUnread') : '') })}
            aria-current={selectedId === conversation.id ? 'page' : undefined}
            title={conversation.name} onClick={() => onSelect(conversation)}
            onPointerEnter={event => { if (event.pointerType === 'mouse' && selectedId !== conversation.id) onPrefetch?.(conversation) }}
            onPointerDown={event => { onPrefetch?.(conversation); onEntryPointerDown(conversation, event) }}
            onPointerMove={onEntryPointerMove}
            onPointerUp={onEntryPointerEnd} onPointerCancel={onEntryPointerEnd} onPointerLeave={onEntryPointerEnd}
            onContextMenu={event => onEntryContextMenu(conversation, event)}>
            <span className={desktop ? "desktop-conversation-rail-marker" : "conversation-avatar-rail-indicator"} aria-hidden="true" />
            <span className="conversation-rail-avatar-anchor">
              <ConversationAvatar conversation={conversation} className={desktop ? "desktop-conversation-rail-avatar" : "conversation-avatar conversation-avatar-rail-photo"} />
              {hasUnread && <span className="conversation-rail-compact-unread left-auto! right-0!" aria-hidden="true">{conversation.unreadCount > 99 ? "99+" : unreadLabel}</span>}
            </span>
            {!expanded && (conversation.muted || category) && (
              <span className="conversation-rail-compact-status" aria-hidden="true">
                <ConversationRailStatus category={category} muted={conversation.muted} />
              </span>
            )}
            <span className={`${prefix}-meta${hasUnread ? " pr-14!" : ""}`} aria-hidden={!showDetails}>
              <span className={`${prefix}-meta-top`}>
                <span className="conversation-rail-title-group">
                  <strong>{conversation.pinnedAt && <Pin className="conversation-rail-pin" size={12} aria-label={trUi("common.pinned")} />} {conversation.name}</strong>
                  <ConversationRailStatus category={category} muted={conversation.muted} />
                </span>
                {desktop ? <span className="desktop-conversation-rail-time-space" aria-hidden="true" /> : <time>{formatConversationTime(conversation.lastMessageAt, uiLocale)}</time>}
              </span>
              {conversation.type === 'group' && conversation.hasTopics && <span className="chat-inbox-topic-line" title={inboxTopicLabel(conversation, trUi('chat.generalDiscussion'))}># {inboxTopicLabel(conversation, trUi('chat.generalDiscussion'))}</span>}
              <span className={`${prefix}-meta-bottom`}>
                <small>{conversation.lastMessage && (conversation.lastMessageSender || (currentUserId != null && conversation.lastMessageSenderId === currentUserId)) && <b className="chat-inbox-sender">{currentUserId != null && conversation.lastMessageSenderId === currentUserId ? trUi('common.you') : conversation.lastMessageSender}: </b>}{conversationPreview(conversation.lastMessage) || (conversation.type === 'group' ? `${conversation.memberCount} thành viên` : trUi("chat.startChat"))}</small>
              </span>
            </span>
            {hasUnread && (
              <span className={`${desktop ? "desktop-conversation-rail-unread" : "conversation-avatar-rail-count"} absolute! right-2! top-1/2! bottom-auto! -translate-y-1/2! whitespace-nowrap`} aria-hidden="true">
                {unreadLabel}
              </span>
            )}
          </button>
          return desktop ? (
            <div key={conversation.id} className={`desktop-conversation-rail-row${conversation.hasTopics ? ' has-topics' : ''}`}>
              {entry}
              <div className={`desktop-conversation-rail-time-actions${hasUnread ? " right-[calc(var(--conversation-time-inset)+36px)]!" : ""}`}>
                <time>{formatConversationTime(conversation.lastMessageAt, uiLocale)}</time>
                <button type="button" className="desktop-conversation-rail-more-action"
                  aria-label={trUi("common.ui.conversationOptionsName", { v1: String(conversation.name) })} aria-haspopup="dialog"
                  title={trUi("chat.chatOptions")}
                  onClick={event => onEntryContextMenu(conversation, event)}>
                  <Ellipsis size={18} aria-hidden="true"/>
                </button>
              </div>
            </div>
          ) : entry
        })}
        {loadError && expanded && <p className={`${prefix}-empty`} role="alert">{loadError}</p>}
        {loadError && <button type="button" className={desktop ? "desktop-conversation-rail-load" : "conversation-avatar-rail-more"} title={trUi("chat.loadChatFailed")} aria-label={trUi("chat.retryConversations")} onClick={() => void onRetry()}><RefreshCw size={desktop ? 18 : 17} aria-hidden="true" /></button>}
        {items.length === 0 && (expanded || headerOwnsControls && !keepDetailsMounted) && !loadError && !loadingMore && !hasMore && (
          <ConversationRailEmpty key={emptyKind} kind={emptyKind} onAction={() => {
            if (emptyKind === 'search') onSearchChange('')
            else if (emptyKind === 'all') onCreate()
            else { onFilterChange('all'); onCategoryChange?.(null) }
          }} />
        )}
        {hasMore && (
          <button type="button" className={desktop ? "desktop-conversation-rail-load" : "conversation-avatar-rail-more"}
            title={desktop ? trUi("chat.moreConversations") : trUi("chat.loadMore")} aria-label={desktop ? trUi("chat.moreConversations") : trUi("chat.loadMore")}
            disabled={loadingMore} onClick={() => void onLoadMore()}>
            <RefreshCw size={desktop ? 18 : 17} aria-hidden="true" className={!desktop && loadingMore ? 'rail-spinning' : ''} />
          </button>
        )}
      </div>
    </nav>
  )
}
