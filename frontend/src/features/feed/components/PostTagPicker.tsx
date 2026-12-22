import { useUiTranslation } from '@/shared/i18n/locale'
import type { Dispatch, SetStateAction } from 'react'
import { Check, Search, UserRoundPlus, X } from 'lucide-react'
import UserAvatar from '../../../shared/ui/UserAvatar'

export type TaggedFriend = { id: number; username: string; displayName: string }
const MAX_TAGGED_FRIENDS = 10

export default function PostTagPicker({
  tagPickerOpen, tagQuery, setTagQuery, taggableFriends, taggedFriends, setTaggedFriends, disabled, onClose,
}: {
  tagPickerOpen: boolean
  tagQuery: string
  setTagQuery: (query: string) => void
  taggableFriends: TaggedFriend[]
  taggedFriends: TaggedFriend[]
  setTaggedFriends: Dispatch<SetStateAction<TaggedFriend[]>>
  disabled: boolean
  onClose: () => void
}) {
  const trUi = useUiTranslation()

  const normalizedQuery = tagQuery.trim().toLocaleLowerCase('vi')
  const matchingFriends = taggableFriends.filter(friend =>
    !normalizedQuery || friend.username.toLocaleLowerCase('vi').includes(normalizedQuery)
      || friend.displayName.toLocaleLowerCase('vi').includes(normalizedQuery)
  ).slice(0, 12)

  return (
    <section className="smart-tag-picker grid min-w-0 gap-2.5 rounded-xl border border-solid border-border-subtle bg-surface-page p-3 overlay-compact:p-2.5" aria-label={trUi("feed.tagFriends")}>
      <div className="smart-tag-picker-heading flex items-center justify-between gap-2">
        <strong className="inline-flex items-center gap-2 text-[length:--spacing(3.25)] font-[680] text-foreground"><UserRoundPlus size={17} aria-hidden="true" />{trUi("feed.tagFriends")}</strong>
        <button type="button" className="inline-grid size-7.5 place-items-center rounded-lg border-0 bg-transparent text-muted-foreground hover:bg-secondary" aria-label={trUi("common.ui.closeFriendPicker")} disabled={disabled} onClick={onClose}><X size={17} aria-hidden="true" /></button>
      </div>
      {taggedFriends.length > 0 && (
        <div className="smart-tag-selected flex flex-wrap gap-1.5" aria-label={trUi("common.ui.taggedFriends")}>
          {taggedFriends.map(friend => (
            <span className="smart-tag-chip inline-flex max-w-full items-center gap-1.5 rounded-full bg-secondary py-1.25 pr-1.25 pl-2.5 text-[length:var(--text-xs)] font-[640] text-primary" key={friend.id}>
              {friend.displayName || friend.username}
              <button type="button" className="inline-grid size-5.5 shrink-0 place-items-center rounded-full border-0 bg-transparent text-muted-foreground hover:bg-primary/15" disabled={disabled} aria-label={trUi("common.ui.removeTagNamed", { v1: String(friend.displayName || friend.username) })}
                onClick={() => setTaggedFriends(current => current.filter(item => item.id !== friend.id))}>
                <X size={13} aria-hidden="true" />
              </button>
            </span>
          ))}
        </div>
      )}
      {tagPickerOpen && <>
        <label className="smart-tag-search flex min-h-10 items-center gap-2 rounded-[--spacing(2.5)] border border-solid border-border-subtle bg-card px-2.75 py-0 text-[length:--spacing(3.25)] text-muted-foreground focus-within:border-primary/50 focus-within:ring-2 focus-within:ring-primary/10">
          <Search size={17} aria-hidden="true" />
          <input type="search" className="min-h-9.25 min-w-0 flex-1 border-0 bg-transparent p-0 text-foreground outline-none" aria-label={trUi("common.ui.findFriendsToTag")} value={tagQuery}
            onChange={event => setTagQuery(event.target.value)}
            disabled={disabled} placeholder={trUi("common.ui.searchNameAccount")} />
        </label>
        <div className="smart-tag-results grid max-h-50 gap-0.75 overflow-y-auto overscroll-contain" role="group" aria-label={trUi("contacts.friendList")}>
          {matchingFriends.map(friend => {
            const selected = taggedFriends.some(item => item.id === friend.id)
            return <button key={friend.id} type="button" className="smart-tag-person box-border flex min-h-12.25 w-full items-center gap-2.25 rounded-[--spacing(2.25)] border border-solid border-transparent bg-transparent px-2 py-1.25 text-left text-foreground hover:border-border-subtle hover:bg-secondary aria-pressed:border-border-subtle aria-pressed:bg-secondary" aria-pressed={selected}
              disabled={disabled || (!selected && taggedFriends.length >= MAX_TAGGED_FRIENDS)}
              onClick={() => setTaggedFriends(current => current.some(item => item.id === friend.id)
                ? current.filter(item => item.id !== friend.id)
                : current.length >= MAX_TAGGED_FRIENDS ? current : [...current, friend])}>
              <UserAvatar username={friend.username} name={friend.displayName || friend.username} className="smart-tag-avatar size-8.5 basis-8.5 rounded-full" />
              <span className="grid min-w-0 flex-1 gap-0.5"><strong className="truncate text-[length:var(--text-xs)] font-[650]">{friend.displayName || friend.username}</strong><small className="text-[length:--spacing(2.75)] text-muted-foreground">@{friend.username}</small></span>
              {selected && <Check size={19} aria-hidden="true" className="smart-tag-selected-icon shrink-0 text-primary" />}
            </button>
          })}
          {matchingFriends.length === 0 && <p className="smart-tag-empty m-0 px-1.25 py-3 text-center text-[length:--spacing(2.75)] leading-[1.45] text-muted-foreground">
            {taggableFriends.length ? trUi("chat.noMatchingFriends") : trUi('feed.tagEmpty')}
          </p>}
        </div>
        <small className="smart-tag-hint m-0 text-[length:--spacing(2.75)] leading-[1.45] text-muted-foreground">{trUi('feed.tagLimit', { count: MAX_TAGGED_FRIENDS })}</small>
      </>}
    </section>
  )
}