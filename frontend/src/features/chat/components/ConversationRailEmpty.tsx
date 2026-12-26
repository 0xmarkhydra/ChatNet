import { useUiTranslation } from '@/shared/i18n/locale'
import { ArrowRight } from 'lucide-react'
import '../styles/conversation-rail-empty.css'

type Kind = 'all' | 'unread' | 'groups' | 'folder' | 'search'

const MASCOT_BY_KIND: Record<Kind, string> = {
  all: '/stickers/sovi/clean/sovi-hi.webp',
  unread: '/stickers/sovi/clean/sovi-ok.webp',
  groups: '/stickers/sovi/clean/sovi-party.webp',
  folder: '/stickers/sovi/clean/sovi-travel.webp',
  search: '/stickers/sovi/clean/meme-dramatic-zoom.webp',
}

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
      <img
        src={MASCOT_BY_KIND[kind]}
        alt=""
        draggable={false}
        loading="lazy"
        decoding="async"
        className="mx-auto mb-ui-1 size-24 select-none object-contain"
      />
      <strong>{trUi(title)}</strong>
      <p>{trUi(description)}</p>
      <button type="button" className="chat-rail-empty-action" onClick={onAction}>
        {trUi(action)} <ArrowRight size={15} aria-hidden="true" />
      </button>
    </div>
  )
}
