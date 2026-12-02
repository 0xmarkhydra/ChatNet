import { useUiTranslation } from '@/shared/i18n/locale'
import { conversationPreview } from '../utils/conversationPreview'
import { useMemo, useState } from 'react'
import { createPortal } from 'react-dom'
import { ArrowLeft, BellOff, Hash, MessageSquarePlus, MoreVertical, Search, X } from 'lucide-react'
import GroupChannelCreateForm from './GroupChannelCreateForm'
import UserAvatar from '../../../shared/ui/UserAvatar'
import type { GroupChannel } from '../utils/groupChannels'
import '../styles/group-channel-sidebar.css'

export type GroupChannelMenuActions = {
  groupId: number
  userId: number
  canEdit: boolean
  canLeave: boolean
  canManage: boolean
  canCreateChannel: boolean
  channelCreateBusy: boolean
  groupMuted?: boolean
  request: (path: string, init?: RequestInit) => Promise<Response>
  notify: (message: string, kind?: 'success' | 'error' | 'warning') => void
  onGroupRenamed: (name: string) => void
  onGroupNotificationChanged: (muted: boolean) => void
  onToggleGroupNotifications: () => void
  notificationBusy: boolean
  onChannelsChanged: () => Promise<void>
  onChannelDeleted: () => Promise<void>
  onLeftGroup: () => void
  onShowGroupInfo: () => void
  onShowChannelInfo: (id: number) => void
  onShowGroupManagement: (section: 'members' | 'details' | 'permissions' | 'requests' | 'rules' | 'activity') => void
  onCreateGroupActivity: (kind: 'poll' | 'note' | 'reminder') => void
  onCreateChannel: (name: string, description: string) => Promise<boolean>
}

type Props = {
  groupName: string
  memberCount: number
  groupAvatarUrl?: string
  channels: GroupChannel[]
  selectedId: number
  unreadAvailable: boolean
  open: boolean
  onSelect: (id: number) => void
  actions?: GroupChannelMenuActions
  headerQuery?: string
  onBack?: () => void
  headerTarget?: HTMLElement | null
}

/** Deterministic topic initials provide a fallback when a channel has no avatar. */
export const channelTopicPreview = (name: string, topic: string) => {
  const value = (topic.trim() || name.trim()).normalize('NFC')
  const words = value.split(/\s+/).filter(Boolean)
  return words.length > 1
    ? (words[0][0] + words[words.length - 1][0]).toLocaleUpperCase('vi-VN')
    : (words[0] || '#').slice(0, 2).toLocaleUpperCase('vi-VN')
}

export const channelTopicTone = (name: string, topic: string) => {
  const value = topic.trim() || name.trim()
  let hash = 0
  for (const point of value) hash = (hash * 31 + point.codePointAt(0)!) >>> 0
  return hash % 6
}

const formatChannelTime = (timestamp?: string) => {
  if (!timestamp) return ''
  const date = new Date(timestamp)
  if (!Number.isFinite(date.getTime())) return ''
  const now = new Date()
  return date.toDateString() === now.toDateString()
    ? date.toLocaleTimeString('vi-VN', { hour: '2-digit', minute: '2-digit' })
    : date.toLocaleDateString('vi-VN', { day: '2-digit', month: '2-digit' })
}

export default function GroupChannelSidebar({
  groupName, memberCount, groupAvatarUrl, channels, selectedId, unreadAvailable, open, onSelect, headerQuery, actions, onBack, headerTarget,
}: Props) {
  const trUi = useUiTranslation()

  const [localSearch, setSearch] = useState('')
  const [searchOpen, setSearchOpen] = useState(false)
  const [menuOpen, setMenuOpen] = useState(false)
  const [creating, setCreating] = useState(false)
  const search = headerQuery ?? localSearch
  const filtered = useMemo(() => channels.filter(channel =>
    (channel.name + ' ' + channel.description + ' ' + channel.lastMessage).toLocaleLowerCase('vi-VN')
      .includes(search.trim().toLocaleLowerCase('vi-VN'))), [channels, search])

  const header = (
    <header className="chat-topic-header">
        <button type="button" className="chat-topic-back" onClick={onBack} aria-label={trUi('common.ui.backList')}><ArrowLeft size={22}/></button>
        <UserAvatar name={groupName} group imageUrl={groupAvatarUrl} className="chat-topic-group-avatar"/>
        <button type="button" className="chat-topic-identity" onClick={actions?.onShowGroupInfo}>
          <strong>{groupName}</strong><small>{memberCount} {trUi('chat.members').toLowerCase()}</small>
        </button>
        <button type="button" aria-label={trUi('common.search')} aria-expanded={searchOpen} onClick={() => { setSearchOpen(value => !value); setSearch('') }}><Search size={23}/></button>
        <div className="chat-topic-menu-anchor">
          <button type="button" aria-label={trUi('chat.groupInfo')} aria-expanded={menuOpen} onClick={() => setMenuOpen(value => !value)}><MoreVertical size={23}/></button>
          {menuOpen && <div className="chat-topic-menu">
            <button type="button" onClick={() => { setMenuOpen(false); onSelect(0) }}>{trUi('chat.generalDiscussion')}</button>
            {actions?.canCreateChannel && <button type="button" onClick={() => { setMenuOpen(false); setCreating(true) }}>{trUi('chat.newChannel')}</button>}
            {actions && <button type="button" onClick={() => { setMenuOpen(false); actions.onShowGroupInfo() }}>{trUi('chat.groupInfo')}</button>}
          </div>}
        </div>
      </header>
  )

  return (
    <aside className={open ? 'group-channel-sidebar open' : 'group-channel-sidebar'}
      aria-label={trUi("chat.channels")}>
      <div className="desktop-topic-header">{header}</div>
      {headerTarget && createPortal(header, headerTarget)}
      {(searchOpen || headerQuery !== undefined) && <div className="group-channel-sidebar-topbar">
        <label className="group-channel-sidebar-search">
          <Search size={17} aria-hidden="true" />
          <input autoFocus={searchOpen} type="search" aria-label={trUi("common.ui.findChannel")} placeholder={trUi("common.ui.findChannelPlaceholder")}
            value={search} onChange={event => setSearch(event.target.value)} />
          {search && <button type="button" aria-label={trUi("common.ui.clearChannelSearch")} onClick={() => setSearch('')}><X size={15}/></button>}
        </label>
      </div>}
      {!unreadAvailable && <p className="group-channel-unread-unavailable" role="status">
        Số tin chưa đọc theo kênh chưa khả dụng. Cần cập nhật backend.
      </p>}
      <nav className="group-channel-sidebar-list" aria-label={trUi("common.ui.switchChannel")}>
        {filtered.length === 0 && <p className="group-channel-sidebar-empty">Không tìm thấy kênh phù hợp.</p>}
        {filtered.map(channel => {
          const preview = conversationPreview(channel.lastMessage);
          const sender = preview ? (channel.lastMessageSenderId != null && channel.lastMessageSenderId === actions?.userId ? trUi('common.you') : channel.lastMessageSender) : undefined;
          return (
          <div className="group-channel-sidebar-item" key={channel.id}>
            <button type="button"
              className={`group-channel-sidebar-row${channel.id === selectedId ? ' selected' : ''}${channel.muted ? ' is-muted' : ''}`}
              aria-current={channel.id === selectedId ? 'page' : undefined}
              aria-label={trUi("common.ui.openChannelNamed", { v1: String(channel.name), v2: String(channel.unreadCount ? `, ${channel.unreadCount} tin chưa đọc` : '') })}
              title={channel.name}
              onClick={() => onSelect(channel.id)}
              onContextMenu={event => event.preventDefault()}>
              <span className="group-channel-sidebar-content">
                <span className="group-channel-sidebar-name-row">
                  <span className="group-channel-sidebar-name-status">
                    <Hash size={19} className={channel.id === 0 ? 'chat-topic-hash is-general' : 'chat-topic-hash'} aria-hidden="true"/><strong>{channel.id === 0 ? trUi('chat.generalDiscussion') : channel.name}</strong>
                    {channel.muted && <BellOff size={13} className="group-channel-sidebar-muted" aria-label={trUi("common.ui.channelMuted")} />}
                  </span>
                  <time>{formatChannelTime(channel.lastMessageAt)}</time>
                </span>
                <span className="group-channel-sidebar-meta-row">
                  <small title={sender ? `${sender}: ${preview}` : preview || trUi("chat.emptyMessages")}>{sender && <span className="chat-topic-sender">{sender}: </span>}{preview || trUi("chat.emptyMessages")}</small>
                  {channel.unreadCount > 0 && <b className="group-channel-unread" aria-label={trUi("common.ui.unreadCount", { v1: String(channel.unreadCount) })}>
                    {channel.unreadCount}
                  </b>}
                </span>
              </span>
            </button>
          </div>
          )
        })}
      </nav>
      {actions?.canCreateChannel && <div className="chat-topic-create-footer">
        {creating ? <GroupChannelCreateForm busy={actions.channelCreateBusy} onCreate={actions.onCreateChannel} onCancel={() => setCreating(false)}/> : <button type="button" className="chat-topic-create" onClick={() => setCreating(true)}><span>{trUi('chat.newChannel')}</span><MessageSquarePlus size={24}/></button>}
      </div>}
    </aside>
  )
}