import { useUiTranslation } from '@/shared/i18n/locale'
import type { useAppChatSearchState } from '../hooks/useAppChatSearchState'
import type { useFriendSearch } from '../../features/contacts/hooks/useFriendSearch'
import type { useChatQuickSearch } from '../../features/chat/hooks/useChatQuickSearch'
import type { NavigateFunction } from 'react-router-dom'
import type { Tab } from '../../shared/types/navigation'
import type { ComponentProps } from 'react'
import ChatQuickSearch from '../../features/chat/components/ChatQuickSearch'
import HeaderSearch from './HeaderSearch'
import UiIcon from '../../shared/ui/UiIcon'
import { searchLabels } from './headerContext'

type Results = ComponentProps<typeof ChatQuickSearch>

type Props = {
  tab: Tab
  onMobileOpen?: () => void
  mobile?: { scope: string; query: string; onQuery: (value: string) => void; target?: "conversations" | "channels"; onClose?: () => void } | null
  search: Pick<ReturnType<typeof useAppChatSearchState>, 'quickSearchAnchorRef' | 'globalSearch' | 'quickSearchOpen' | 'setQuickSearchOpen' | 'setGlobalSearch'>
  contacts: Pick<ReturnType<typeof useFriendSearch>, 'friendQuery' | 'setFriendQuery'>
  conversationSearching: boolean
  setTab: (tab: Tab) => void
  navigate: NavigateFunction
  quickResults: ReturnType<typeof useChatQuickSearch>
  onContact: Results['onContact']
  onHit: Results['onHit']
}

/** Shared header search behavior, including route-aware chat and profile interactions. */
export default function AppQuickSearch({
  tab, mobile, onMobileOpen, search, contacts, conversationSearching,
  setTab, navigate, quickResults, onContact, onHit,
}: Props) {
  const { quickSearchAnchorRef: anchorRef, globalSearch, quickSearchOpen, setQuickSearchOpen, setGlobalSearch } = search
  const { friendQuery, setFriendQuery } = contacts
  const { results, loading, error, retry } = quickResults
  const trUi = useUiTranslation()
  const searchText = searchLabels(tab, trUi)
  if (mobile === null) return null
  if (mobile) return (
    <HeaderSearch
      key={mobile.scope}
      anchorRef={anchorRef}
      icon={<UiIcon name="search" size={27} />}
      value={mobile.query}
      maxLength={120}
      placeholder={mobile.target === "channels" ? trUi("common.ui.findChannelPlaceholder") : tab === "chat" ? trUi("chat.searchConversations") : searchText.placeholder}
      ariaLabel={mobile.target === "channels" ? trUi("common.ui.findChannel") : searchText.ariaLabel}
      onChange={mobile.onQuery}
      onMobileOpen={onMobileOpen}
      onMobileClose={mobile.onClose ?? (() => mobile.onQuery(''))}
    />
  )
  return (
    <HeaderSearch
      anchorRef={anchorRef}
      icon={<UiIcon name="search" size={27} />}
      value={tab === 'contacts' ? friendQuery : globalSearch}
      maxLength={tab === 'feed' || tab === 'chat' ? 120 : undefined}
      placeholder={searchText.placeholder}
      ariaLabel={searchText.ariaLabel}
      onMobileSearchSubmit={tab === 'chat' ? undefined : (query) => navigate('/search?q=' + encodeURIComponent(query))}
      expanded={tab === 'chat' && conversationSearching && quickSearchOpen}
      controls={tab === 'chat' ? 'chat-quick-search-results' : undefined}
      onKeyDown={(event) => {
        if (tab === 'discover' && event.key === 'Enter') {
          event.preventDefault()
          navigate('/search?q=' + encodeURIComponent(globalSearch.trim()))
        }
        if (tab === 'chat' && event.key === 'Escape') {
          event.preventDefault()
          event.stopPropagation()
          setQuickSearchOpen(false)
        }
      }}
      onFocus={() => {
        if (tab === 'chat' && globalSearch.trim()) setQuickSearchOpen(true)
      }}
      onClick={() => {
        if (tab === 'chat' && globalSearch.trim()) setQuickSearchOpen(true)
      }}
      onChange={(value) => {
        if (tab === 'contacts') setFriendQuery(value)
        else if (tab === 'profile') {
          setGlobalSearch(value)
          setTab('feed')
        } else {
          setGlobalSearch(value)
          if (tab === 'chat') setQuickSearchOpen(Boolean(value.trim()))
        }
      }}
      results={tab === 'chat' && conversationSearching && quickSearchOpen ? (
        <ChatQuickSearch
          results={results}
          loading={loading}
          error={error}
          onRetry={retry}
          onClose={() => setQuickSearchOpen(false)}
          onContact={onContact}
          onHit={onHit}
        />
      ) : undefined}
    />
  )
}