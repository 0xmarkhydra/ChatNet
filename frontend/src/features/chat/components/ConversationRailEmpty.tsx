import { useUiTranslation } from '@/shared/i18n/locale'
import { ArrowRight } from 'lucide-react'
import '../styles/conversation-rail-empty.css'

type Kind = 'all' | 'unread' | 'groups' | 'folder' | 'search'

export default function ConversationRailEmpty({ kind, onAction }: {
  kind: Kind
  onAction: () => void
}) {
  const trUi = useUiTranslation()
  const copy = {
    all: ['chat.emptyInboxTitle', 'chat.emptyInboxDescription', 'chat.newConversation'],
    unread: ['chat.emptyUnreadTitle', 'chat.emptyUnreadDescription', 'chat.emptyViewAll'],
    groups: ['chat.emptyGroupsTitle', 'chat.emptyGroupsDescription', 'chat.emptyViewAll'],
    folder: ['chat.emptyFolderTitle', 'chat.emptyFolderDescription', 'chat.emptyViewAll'],
    search: ['chat.emptySearchTitle', 'chat.emptySearchDescription', 'common.clearSearch'],
  } as const
  const [title, description, action] = copy[kind]
  return (
    <div className="chat-rail-empty-state" data-empty-kind={kind} role="status">
      <svg className="chat-rail-empty-art" viewBox="0 0 180 140" aria-hidden="true" focusable="false">
        <circle cx="90" cy="67" r="53" fill="#eaf4ff" />
        <ellipse cx="91" cy="119" rx="35" ry="5" fill="#b9d6ed" opacity=".38" />
        <g className="chat-rail-empty-sparkles" fill="#edb956">
          <path d="M30 34l2.5 7.5L40 44l-7.5 2.5L30 54l-2.5-7.5L20 44l7.5-2.5z" />
          <path d="M145 17l2 6 6 2-6 2-2 6-2-6-6-2 6-2z" />
          <circle cx="153" cy="83" r="3" />
          <circle cx="25" cy="86" r="2.5" />
        </g>
        <g className="chat-rail-empty-buddy">
          <path d="M48 61c0-13 10-24 23-24h39c13 0 23 11 23 24v18c0 13-10 24-23 24H79l-16 11 3-12c-10-2-18-11-18-23z" fill="#fff" stroke="#75a7d8" strokeWidth="2.5" strokeLinejoin="round" />
          <path d="M60 57c2-7 8-11 15-11" fill="none" stroke="#cde4fb" strokeWidth="4" strokeLinecap="round" />
          <g fill="#315b84">
            <ellipse cx="78" cy="68" rx="3.5" ry="4.5" />
            <ellipse cx="105" cy="68" rx="3.5" ry="4.5" />
          </g>
          <ellipse cx="67" cy="77" rx="6" ry="3" fill="#ffd5d7" />
          <ellipse cx="116" cy="77" rx="6" ry="3" fill="#ffd5d7" />
          <path d="M84 78q7 9 14 0" fill="none" stroke="#315b84" strokeWidth="2.5" strokeLinecap="round" />
          {kind === 'unread' ? <g><circle cx="128" cy="42" r="16" fill="#d9f5e7" stroke="#fff" strokeWidth="3" /><path d="m120 42 5 5 10-11" fill="none" stroke="#32966d" strokeWidth="3" strokeLinecap="round" strokeLinejoin="round" /></g>
            : kind === 'search' ? <g stroke="#397fb8" strokeWidth="3" fill="none"><circle cx="130" cy="38" r="10" fill="#eaf4ff" /><path d="m138 46 8 8" strokeLinecap="round" /></g>
            : kind === 'folder' ? <path d="M119 31h10l4 5h12v17h-26z" fill="#ffe5a9" stroke="#d5a14b" strokeWidth="2" strokeLinejoin="round" />
            : <g><path d="M120 23h21a10 10 0 0 1 10 10v7a10 10 0 0 1-10 10h-8l-7 6v-6h-6a10 10 0 0 1-10-10v-7a10 10 0 0 1 10-10z" fill="#b7dcff" stroke="#fff" strokeWidth="2.5" /><path d="M120 36h21" stroke="#6599c7" strokeWidth="3" strokeLinecap="round" strokeDasharray="1 9" /></g>}
        </g>
      </svg>
      <strong>{trUi(title)}</strong>
      <p>{trUi(description)}</p>
      <button type="button" className="chat-rail-empty-action" onClick={onAction}>
        {trUi(action)} <ArrowRight size={15} aria-hidden="true" />
      </button>
    </div>
  )
}
