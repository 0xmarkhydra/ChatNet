import { useUiTranslation } from '@/shared/i18n/locale'
import { useState } from 'react'
import { Search } from 'lucide-react'
import { chatEmojiGroups, searchChatEmojis } from './emojiCatalog'

type Props = {
  onSelect: (emoji: string) => void
  selectedEmoji?: string
  label?: string
}

export default function EmojiPicker({ onSelect, selectedEmoji, label = 'Danh sách emoji' }: Props) {
  const trUi = useUiTranslation()

  const [search, setSearch] = useState('')
  const [category, setCategory] = useState(chatEmojiGroups[0].id)
  const emojis = searchChatEmojis(search, category)

  return (
    <div className="chat-emoji-picker box-border w-full min-w-0 rounded-2xl bg-card p-2.5 text-foreground" role="group" aria-label={label}>
      <div className="chat-emoji-picker-search flex h-10 items-center gap-2 rounded-lg border border-border px-3 text-muted-foreground focus-within:ring-2 focus-within:ring-ring">
        <Search size={16} aria-hidden="true" />
        <input
          type="search" className="h-full w-full min-w-0 border-0! bg-transparent! p-0! text-sm! text-foreground! shadow-none! outline-none!"
          aria-label={trUi("chat.emojiSearch")}
          placeholder={trUi("chat.emojiPlaceholder")}
          value={search}
          onChange={event => setSearch(event.target.value)}
        />
      </div>
      <div className="chat-emoji-picker-categories flex justify-between gap-0.5 border-b border-border py-2" role="group" aria-label={trUi("chat.emojiCategory")}>
        {chatEmojiGroups.map(group => (
          <button
            key={group.id}
            type="button"
            className={`min-w-0 flex-1 rounded-lg border-0! bg-transparent! p-1! text-lg hover:bg-accent! aria-pressed:bg-accent! ${category === group.id && !search ? 'selected' : ''}`}
            aria-label={group.name}
            aria-pressed={category === group.id && !search}
            title={group.name}
            onClick={() => { setCategory(group.id); setSearch('') }}
          >{group.icon}</button>
        ))}
      </div>
      <div className="chat-emoji-picker-heading py-2 text-xs font-semibold text-muted-foreground">
        {search ? trUi("common.searchResults") : chatEmojiGroups.find(group => group.id === category)?.name}
      </div>
      <div className="chat-emoji-picker-grid grid max-h-56 grid-cols-6 gap-1 overflow-y-auto overscroll-contain" role="group" aria-label={trUi("chat.selectEmoji")}>
        {emojis.length > 0 ? emojis.map(({ emoji, label: emojiLabel }) => (
          <button
            key={emoji}
            type="button"
            className={`grid aspect-square place-items-center rounded-lg border-0! bg-transparent! p-0! text-xl hover:bg-accent! aria-pressed:bg-accent! ${selectedEmoji === emoji ? 'selected' : ''}`}
            aria-label={emojiLabel}
            aria-pressed={selectedEmoji === emoji}
            title={emojiLabel}
            onClick={() => onSelect(emoji)}
          >{emoji}</button>
        )) : <p className="chat-emoji-picker-empty col-span-full text-sm text-muted-foreground">{trUi("chat.noEmoji")}</p>}
      </div>
    </div>
  )
}