import { useUiTranslation } from '@/shared/i18n/locale'
import { useMemo, useState, type ReactNode } from 'react'
import { useLocation, useNavigate } from 'react-router-dom'
import { Clock3, Search, UsersRound, X } from 'lucide-react'
import type { Conversation } from '../../chat'
import type { FriendConnection } from '../types'
import { CallCenter } from '../../calls'
import AmbientInterpretation from '../../calls/components/AmbientInterpretation'
import ContactCallConversationSection from './ContactCallConversationSection'
import '../styles/unified-contacts.css'

type Section = 'directory' | 'groups' | 'invitations' | 'overview' | 'calls' | 'translation' | 'interpretation'

type Props = {
  contactsContent: ReactNode
  conversations: Conversation[]
  friends: FriendConnection[]
  incomingRequests: number
  request: (path: string, init?: RequestInit) => Promise<Response>
  userId: number
  token: string
  targetLanguage: string
  friendQuery: string
  mobileSearch?: { query: string; onQuery: (value: string) => void }
  setFriendQuery: (value: string) => void
  onOpenChat: (id: number) => void
  onNavigate: (tab: 'feed' | 'chat' | 'contacts') => void
}

const navItems = [
  { id: 'directory', title: 'contacts.friendList', label: 'contacts.friends' },
  { id: 'groups', title: 'chat.groupList', label: 'contacts.groupChats' },
  { id: 'invitations', title: 'contacts.friendRequests', label: 'contacts.requests' },
  { id: 'calls', title: 'calls.history', label: 'common.ui.call' },
  { id: 'overview', title: 'contacts.discoverFriends', label: 'discover.discover' },
  { id: 'translation', title: 'contacts.callTranslation', label: 'chat.aiTranslation' },
  { id: 'interpretation', title: 'calls.ambientTitle', label: 'calls.ambientTab' },
] as const

const paths: Record<Section, string> = {
  directory: '/contacts',
  groups: '/contacts/groups',
  invitations: '/contacts/requests',
  calls: '/contacts/calls',
  overview: '/contacts/overview',
  translation: '/contacts/translation',
  interpretation: '/contacts/interpretation',
}

export function contactsSectionFromPath(pathname: string): Section {
  if (pathname === '/contacts/groups') return 'groups'
  if (pathname === '/contacts/requests') return 'invitations'
  if (pathname === '/contacts/overview') return 'overview'
  if (pathname === '/contacts/calls') return 'calls'
  if (pathname === '/contacts/translation') return 'translation'
  if (pathname === '/contacts/interpretation') return 'interpretation'
  return 'directory'
}

export default function UnifiedContactsPage({
  contactsContent, conversations, friends, incomingRequests, request, userId, token,
  targetLanguage, friendQuery, setFriendQuery, mobileSearch, onOpenChat, onNavigate,
}: Props) {
  const trUi = useUiTranslation()

  const { pathname } = useLocation()
  const navigate = useNavigate()
  const section = contactsSectionFromPath(pathname)
  const [localGroupQuery, setLocalGroupQuery] = useState('')
  const groupQuery = mobileSearch?.query ?? localGroupQuery
  const setGroupQuery = mobileSearch?.onQuery ?? setLocalGroupQuery
  const normalizedGroupQuery = groupQuery.trim().toLocaleLowerCase('vi-VN')
  const navigateTo = (next: Section) => {
    if (next !== section) {
      setFriendQuery('')
      setGroupQuery('')
      navigate(paths[next])
    }
  }
  const groups = useMemo(() => conversations.filter(conversation => conversation.type === 'group' && conversation.name.toLocaleLowerCase('vi-VN').includes(normalizedGroupQuery)), [conversations, normalizedGroupQuery])
  const otherContacts = useMemo(() => {
    const usernames = new Set(friends.map(friend => friend.username.toLocaleLowerCase('vi-VN')))
    const userIds = new Set(friends.map(friend => friend.id))
    return conversations.filter(conversation => conversation.type === 'direct'
      && conversation.name.toLocaleLowerCase('vi-VN').includes(normalizedGroupQuery)
      && !(conversation.otherUsername && usernames.has(conversation.otherUsername.toLocaleLowerCase('vi-VN')))
      && !(conversation.otherUserId && userIds.has(conversation.otherUserId)))
  }, [conversations, friends, normalizedGroupQuery])
  const active = navItems.find(item => item.id === section)!
  const isCallSection = section === 'calls' || section === 'translation'

  return <section className="unified-contacts" aria-label={trUi("common.ui.contactsCalls")}>
    <div className="unified-contacts-nav">
      <h1 className="unified-contacts-visually-hidden">{trUi("contacts.directory")}</h1>
      <nav aria-label={trUi("common.ui.contactCategories")}>
        {navItems.map(({ id, title, label }) => <button
          type="button" key={id}
          className={'unified-contacts-nav-item' + (section === id ? ' active' : '')}
          aria-current={section === id ? 'page' : undefined}
          title={trUi(title)}
          onClick={() => navigateTo(id)}
        >
          <span>{trUi(label)}</span>
          {id === 'invitations' && incomingRequests > 0 && <small className="unified-contacts-count">{incomingRequests > 99 ? '99+' : incomingRequests}</small>}
        </button>)}
      </nav>
    </div>
    <div className="unified-contacts-main">
      {!mobileSearch && section !== 'interpretation' && <header className="unified-contacts-heading">
        <div><h1>{trUi(active.title)}</h1><p>{isCallSection ? trUi('contacts.callHint') : section === 'groups' ? trUi('contacts.groupHint') : trUi('contacts.directoryHint')}</p></div>
        {section === 'calls' && <span className="unified-contacts-heading-note"><Clock3 size={15} />{trUi("common.recent")}</span>}
      </header>}
      <div className={'unified-contacts-content' + (isCallSection ? ' is-calls' : '')}>
        {isCallSection ? <CallCenter
          embedded
          mobileSearch={mobileSearch}
          contactMode={section === 'calls' ? 'history' : 'settings'}
          onContactModeChange={next => navigateTo(next === 'history' ? 'calls' : next === 'directory' ? 'directory' : 'translation')}
          request={request}
          userId={userId}
          token={token}
          conversations={conversations}
          targetLanguage={targetLanguage}
          directoryContent={contactsContent}
          directoryQuery={friendQuery}
          onDirectoryQueryChange={setFriendQuery}
          onDirectoryOpen={() => navigateTo('directory')}
          onNavigate={onNavigate}
          onOpenChat={onOpenChat}
        /> : section === 'interpretation' ? <div className="h-full min-h-0 min-w-0 overflow-hidden bg-background">
          <div className="h-full min-h-0 min-w-0">
            <AmbientInterpretation key={token} request={request} initialTarget={targetLanguage} accountId={userId} />
          </div>
        </div> : section === 'groups' ? <div className="unified-contacts-groups">
          {!mobileSearch && <label className="unified-contacts-group-search">
            <Search size={18} aria-hidden="true" />
            <input value={groupQuery} onChange={event => setGroupQuery(event.target.value)}
              placeholder={trUi("common.ui.searchGroupContacts")} aria-label={trUi("common.ui.findGroupContacts")} />
            {groupQuery && <button type="button" aria-label={trUi("common.ui.clearGroupSearch")}
              onClick={() => setGroupQuery('')}><X size={16} /></button>}
          </label>}
          <ContactCallConversationSection label={trUi("chat.yourGroups")} items={groups} onOpenCallChat={onOpenChat} />
          <ContactCallConversationSection label={trUi("contacts.otherContacts")} items={otherContacts} onOpenCallChat={onOpenChat} />
          {groups.length === 0 && otherContacts.length === 0 && <div className="unified-contacts-empty">
            <UsersRound size={32} aria-hidden="true" />
            <strong>{groupQuery ? trUi("common.noMatching") : trUi('contacts.noGroupsContacts')}</strong>
            <p>{groupQuery ? trUi('common.ui.tryAnotherKeyword') : trUi('contacts.groupsEmptyHint')}</p>
          </div>}
        </div> : contactsContent}
      </div>
    </div>
  </section>
}