// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { renderToStaticMarkup } from 'react-dom/server'
import { expect, it, vi } from 'vitest'
import AppQuickSearch from './AppQuickSearch'
import HeaderActions, { type HeaderActionsProps } from './HeaderActions'
import ConversationRailMenu from '../../features/chat/components/ConversationRailMenu'
import GroupChannelSidebar from '../../features/chat/components/GroupChannelSidebar'
import { validGroupChannels } from '../../features/chat/utils/groupChannels'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)

it('uses one search field without a selector and remounts for the current screen', async () => {
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const navigate = vi.fn()
  const changeConversation = vi.fn()
  const changeChannel = vi.fn()
  function SearchHarness({ target }: { target: 'conversations' | 'channels' }) {
    return <AppQuickSearch tab="chat"
      mobile={{ scope: target, target, query: target === 'channels' ? 'Planning' : 'Alice',
        onQuery: target === 'channels' ? changeChannel : changeConversation }}
      conversationSearching={false}
      search={{ quickSearchAnchorRef: { current: null }, globalSearch: '', quickSearchOpen: false, setQuickSearchOpen: vi.fn(), setGlobalSearch: vi.fn() }}
      contacts={{ friendQuery: '', setFriendQuery: vi.fn() }}
      setTab={vi.fn()} navigate={navigate} quickResults={{ results: { contacts: [], messages: [], files: [] }, loading: false, error: '', retry: vi.fn() }}
      onContact={vi.fn()} onHit={vi.fn()} />
  }
  const openSearch = async () => {
    await act(async () => host.querySelector<HTMLButtonElement>('.appbar-mobile-search-trigger')!.click())
    expect(host.querySelector('select')).toBeNull()
    return host.querySelector<HTMLInputElement>('.appbar-search input')!
  }
  try {
    await act(async () => root.render(<SearchHarness target="conversations" />))
    const conversationInput = await openSearch()
    expect(conversationInput.value).toBe('Alice')
    const conversationPlaceholder = conversationInput.placeholder
    await act(async () => host.querySelector<HTMLButtonElement>('.appbar-mobile-search-back')!.click())
    expect(changeConversation).toHaveBeenCalledWith('')
    expect(changeChannel).not.toHaveBeenCalled()
    await act(async () => root.render(<SearchHarness target="channels" />))
    expect(host.querySelector('.mobile-search-expanded')).toBeNull()
    const channelInput = await openSearch()
    expect(channelInput.value).toBe('Planning')
    expect(channelInput.placeholder).not.toBe(conversationPlaceholder)
    await act(async () => host.querySelector<HTMLButtonElement>('.appbar-mobile-search-back')!.click())
    expect(changeChannel).toHaveBeenCalledWith('')
    expect(navigate).not.toHaveBeenCalled()
  } finally {
    await act(async () => root.unmount())
    host.remove()
  }
})

it('filters the current group channel list with the header query and removes its duplicate input', () => {
  const props = {
    groupName: 'Team', memberCount: 4, selectedId: 0, unreadAvailable: true, open: true,
    channels: validGroupChannels([{ id: 1, name: 'Planning' }, { id: 2, name: 'Design' }], 9),
    onSelect: vi.fn(),
  }
  const mobile = renderToStaticMarkup(<GroupChannelSidebar {...props} headerQuery="planning" />)
  expect(mobile).toContain('Planning')
  expect(mobile).not.toContain('Design')
  expect(mobile).not.toContain('group-channel-sidebar-search')
  const desktop = renderToStaticMarkup(<GroupChannelSidebar {...props} />)
  expect(desktop).toContain('Planning')
  expect(desktop).toContain('Design')
  expect(desktop).toContain('group-channel-sidebar-search')
})
it('renders the header hamburger outside the absolutely positioned rail menu styles', () => {
  const props = { categoryControls: null, filter: 'all' as const, onFilterChange: vi.fn(),
    expanded: true, onCreate: vi.fn(), onExpand: vi.fn(), onCollapse: vi.fn() }
  const header = renderToStaticMarkup(<ConversationRailMenu {...props} headerMode />)
  expect(header).not.toContain('conversation-rail-menu-host')
  expect(header).not.toContain('conversation-rail-menu-trigger')
  expect(header).toContain('appbar-icon-button')
  const rail = renderToStaticMarkup(<ConversationRailMenu {...props} />)
  expect(rail).toContain('conversation-rail-menu-host')
  expect(rail).toContain('conversation-rail-menu-trigger')
})

it('opens Discover from the mobile inbox without adding the shortcut to a conversation detail', async () => {
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const openDiscover = vi.fn()
  const props: HeaderActionsProps = {
    tab: 'chat', desktopSection: null, notificationCount: 0, notificationBadgeText: '',
    onOpenNotifications: vi.fn(), onOpenDiscover: openDiscover,
    chat: { mobileMenu: { categoryControls: null, filter: 'all', onFilterChange: vi.fn() },
      quickCreateOpen: false, onScanQr: vi.fn(), onCreateCommunity: vi.fn(), onToggleQuickCreate: vi.fn(),
      onCloseQuickCreate: vi.fn(), onConnect: vi.fn(), onNewDirect: vi.fn(), onNewGroup: vi.fn() },
    feed: { communitiesOpen: false, onToggleCommunities: vi.fn() },
    profile: { onNewPost: vi.fn() }, notifications: { onNewPost: vi.fn() }, contacts: { onAddFriend: vi.fn() },
  }
  try {
    await act(async () => root.render(<HeaderActions {...props} />))
    const shortcut = host.querySelector<HTMLButtonElement>('button[aria-label="Khám phá"]')
    expect(shortcut).not.toBeNull()
    await act(async () => shortcut?.click())
    expect(openDiscover).toHaveBeenCalledTimes(1)
    await act(async () => root.render(<HeaderActions {...props} chat={{ ...props.chat, mobileMenu: { ...props.chat.mobileMenu!, onToggleRail: vi.fn() } }} />))
    expect(host.querySelector('button[aria-label="Khám phá"]')).toBeNull()
  } finally {
    await act(async () => root.unmount())
    host.remove()
  }
})
