import { useUiTranslation } from '@/shared/i18n/locale'
import { useMemo, useState } from 'react'
import { ChevronRight, Search, UsersRound } from 'lucide-react'
import type { Conversation } from '../../chat'
import UserAvatar from '../../../shared/ui/UserAvatar'

type Props = {
  groups: Conversation[]
  onOpen: (conversationId: number) => void
  onOpenFeed: (group: Conversation) => void
  hasMore: boolean
  loadingMore: boolean
  onLoadMore: () => void
}

/** Community discovery stays in the Feed layout; all chat and management lives in Messages. */
export default function FeedCommunitiesList({ groups, onOpen, onOpenFeed, hasMore, loadingMore, onLoadMore }: Props) {
  const trUi = useUiTranslation()

  const [query, setQuery] = useState('')
  const communities = useMemo(() => groups
    .filter(group => group.type === 'group' && group.name.toLocaleLowerCase('vi-VN').includes(query.trim().toLocaleLowerCase('vi-VN')))
    .sort((a, b) => a.name.localeCompare(b.name, 'vi')), [groups, query])

  return (
    <section className="feed-community-list" aria-label={trUi("common.ui.communityList")}>
      <header className="feed-community-list-heading">
        <div>
          <h2>{trUi("feed.community")}</h2>
          <p>{trUi('feed.communityIntro')}</p>
        </div>
        <span className="feed-community-count">{communities.length}{trUi("common.ui.communityLower")}</span>
      </header>
      <label className="feed-community-search">
        <Search size={18} aria-hidden="true" />
        <input type="search" value={query} onChange={event => setQuery(event.target.value)}
          placeholder={trUi("common.ui.findCommunityPlaceholder")} aria-label={trUi("common.ui.findCommunity")} />
      </label>
      <div className="feed-community-rows">
        {communities.map(group => (
          <div key={group.id} className="feed-community-row flex-wrap">
            <UserAvatar name={group.name} className="feed-community-avatar" imageUrl={group.avatarUrl} group />
            <span className="feed-community-row-copy">
              <strong>{group.name}</strong>
              <small><UsersRound size={13} aria-hidden="true" /> {group.memberCount} thành viên{group.unreadCount > 0 ? ` · ${group.unreadCount} tin chưa đọc` : ''}</small>
              <span className="feed-community-last-message">{group.lastMessage || 'Xem cuộc trò chuyện và các kênh của nhóm'}</span>
            </span>
            <button type="button" className="rounded-lg border border-border px-3 py-2" onClick={() => onOpenFeed(group)}>{trUi('feed.threadTitle')}</button>
            <button type="button" className="rounded-lg border border-border px-3 py-2" onClick={() => onOpen(group.id)} aria-label={trUi("common.ui.openConversationNamed", { v1: String(group.name) })}>{trUi('feed.communityChat')} <ChevronRight size={16} aria-hidden="true" /></button>
          </div>
        ))}
        {communities.length === 0 && (
          <p className="feed-community-empty">{query ? 'Không tìm thấy cộng đồng phù hợp.' : trUi("discover.noCommunities")}</p>
        )}
      </div>
      {hasMore && <button className="feed-community-load" type="button" disabled={loadingMore} onClick={onLoadMore}>
        {loadingMore ? trUi("common.loadingDots") : 'Tải thêm cộng đồng'}
      </button>}
    </section>
  )
}