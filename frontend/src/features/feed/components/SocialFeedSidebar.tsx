import { useUiTranslation } from '@/shared/i18n/locale'
import { useEffect, useMemo, useState, type ReactNode } from 'react'
import { ArrowRight, UserPlus, UsersRound } from 'lucide-react'
import type { FriendConnection, FriendSearchResult } from '../../contacts'
import { SearchField } from '../../../shared/ui/search-field'
import UserAvatar from '../../../shared/ui/UserAvatar'
import { useLatest } from '../../../shared/hooks/useLatest'
import FeedDiscoverCard from './FeedDiscoverCard'
import { sideCardClass, sideCardHeaderClass, sideCardHeadingClass, sideCardLinkClass, sideCardLinkLabelClass } from '../../../shared/ui/sideCardStyles'
import SocialEventsPanel from './SocialEventsPanel'

type Props = {
  username: string
  sessionId: string
  friends: FriendConnection[]
  friendRequests: FriendConnection[]
  friendBusyIds: Set<number>
  request: (path: string, init?: RequestInit) => Promise<Response>
  onFriend: (friend: FriendSearchResult) => void
  onViewUser: (username: string) => void
  onViewContacts: () => void
  onSearchSubmit: (query: string) => void
  communityCard: ReactNode
}

export default function SocialFeedSidebar({
  username, sessionId, friends, friendRequests, friendBusyIds,
  request, onFriend, onViewUser, onViewContacts,
  onSearchSubmit, communityCard,
}: Props) {
  const trUi = useUiTranslation()

  const [searchQuery, setSearchQuery] = useState('')
  const requestRef = useLatest(request)
  const [revision, setRevision] = useState(0)
  const [suggestionsResult, setSuggestionsResult] = useState<{
    sessionId: string
    revision: number
    users: FriendSearchResult[]
    error: boolean
  } | null>(null)
  // A new session or retry is loading immediately, before its request effect
  // runs. Responses from the previous identity are never displayed.
  const currentResult = suggestionsResult?.sessionId === sessionId
    && suggestionsResult.revision === revision ? suggestionsResult : null
  const suggestions = currentResult?.users ?? []
  const suggestionsBusy = currentResult === null
  const suggestionsError = currentResult?.error ?? false
  const connectedIds = useMemo(() => new Set([...friends, ...friendRequests].map(friend => friend.id)), [friends, friendRequests])
  const visible = suggestions.filter(user => user.id > 0 && user.username !== username && !connectedIds.has(user.id)).slice(0, 3)

  useEffect(() => {
    const controller = new AbortController()
    let active = true
    void requestRef.current('/api/users/suggestions', { signal: controller.signal })
      .then(async response => {
        if (!response.ok) throw new Error('Không tải được gợi ý kết nối')
        const data: unknown = await response.json()
        if (!Array.isArray(data)) throw new Error('Dữ liệu kết nối không hợp lệ')
        if (active) {
          setSuggestionsResult({
            sessionId, revision, error: false,
            users: data.filter(user => user && Number.isSafeInteger(user.id) && typeof user.username === 'string'),
          })
        }
      })
      .catch(() => {
        if (active) setSuggestionsResult({ sessionId, revision, error: true, users: [] })
      })
    return () => { active = false; controller.abort() }
  }, [sessionId, revision, requestRef])

  return (
    <aside className="social-feed-side box-border hidden min-w-0 app-desktop:grid app-desktop:grid-cols-[minmax(0,1fr)] app-desktop:content-start app-desktop:gap-4 app-desktop:[&>*]:box-border app-desktop:[&>*]:w-full app-desktop:[&>*]:min-w-0 app-wide:sticky app-wide:top-5 app-wide:flex app-wide:max-h-[calc(100dvh-96px)] app-wide:min-h-0 app-wide:flex-col app-wide:self-start app-wide:gap-[14px] app-wide:overflow-x-hidden app-wide:overflow-y-auto app-wide:overscroll-y-contain app-wide:pr-[5px] app-wide:pb-px app-wide:[scrollbar-width:none] app-wide:[&>*]:flex-none" aria-label={trUi("common.ui.feedSuggestions")}>
      <section className="social-feed-side-card social-feed-search-card box-border" aria-label={trUi("common.ui.searchFeed")}>
        <SearchField value={searchQuery} onValueChange={setSearchQuery} maxLength={120}
          placeholder={trUi("search.searchSocco")} aria-label={trUi("common.ui.findPostAuthor")}
          onKeyDown={event => {
            if (event.key !== 'Enter' || event.nativeEvent.isComposing) return
            event.preventDefault()
            const query = searchQuery.trim()
            if (query) onSearchSubmit(query)
          }}
          className="focus-within:ring-inset"
          trailing={<kbd className="shrink-0 rounded-ui-sm border border-border bg-card px-1.5 py-0.5 text-xs text-muted-foreground" aria-label={trUi("common.ui.globalSearchShortcut")}>Ctrl K</kbd>} />
      </section>
      <section className={`social-feed-side-card social-feed-suggestions ${sideCardClass} min-h-75 app-wide:[@media(max-height:780px)]:min-h-65`} aria-label={trUi("contacts.connectSuggestions")}>
        <header className={sideCardHeaderClass}><h2 className={sideCardHeadingClass}>{trUi("contacts.connectSuggestions")}</h2><button type="button" className={sideCardLinkClass} onClick={onViewContacts}><span className={sideCardLinkLabelClass}>{trUi("common.seeAll") + ' '}<ArrowRight size={16} aria-hidden="true" /></span></button></header>

        {!suggestionsBusy && suggestionsError && <div className="social-feed-side-status mx-0.5 my-5 text-xs leading-normal text-muted-foreground" role="alert">{trUi("contacts.suggestionsFailed")}
          <button type="button" className="border-0 bg-transparent text-primary" onClick={() => setRevision(value => value + 1)}><span className="text-[length:var(--text-xs)] font-bold">{trUi("common.retry")}</span></button>
        </div>}
        {!suggestionsBusy && !suggestionsError && visible.length === 0 && (
          <div className="social-feed-side-empty flex min-h-45 flex-col items-center justify-center gap-2.5 text-center text-muted-foreground"><UsersRound size={23} aria-hidden="true" />
            <p className="m-0 text-xs leading-normal">{trUi("feed.noConnectionSuggestions")}</p>
            <button type="button" className="border-0 bg-transparent text-primary" onClick={onViewContacts}><span className="text-[length:var(--text-xs)] font-bold">{trUi("contacts.findNew")}</span></button>
          </div>
        )}
        <div className="social-feed-suggestion-list mt-3.25 grid grid-cols-[minmax(0,1fr)] gap-2">
          {visible.map(user => (
            <article key={user.id} className="social-feed-suggestion-row flex min-h-16 min-w-0 items-center justify-between gap-2">
              <button type="button" className="social-feed-suggestion-person flex min-w-0 flex-auto items-center gap-3.5 border-0 bg-transparent text-left" onClick={() => onViewUser(user.username)}
                aria-label={trUi("common.ui.viewProfileNamed", { v1: String(user.displayName || user.username) })}>
                <UserAvatar username={user.username} name={user.displayName || user.username} className="social-feed-suggestion-avatar size-12.25 flex-[0_0_49px]" online={user.online} />
                <span className="social-feed-suggestion-info flex min-w-0 flex-col gap-1">
                  <strong className="truncate text-[length:--spacing(3.25)] font-[690] text-foreground">{user.displayName || user.username}</strong>
                  <small className="truncate text-[length:--spacing(2.75)] text-muted-foreground">{typeof user.mutualGroups === 'number' && user.mutualGroups > 0
                    ? trUi("contacts.mutualCount", { count: user.mutualGroups })
                    : user.online ? trUi("profile.active") : '@' + user.username}</small>
                </span>
              </button>
              <button type="button" className="social-feed-connect flex min-h-8 min-w-26 items-center justify-center gap-1.5 rounded-[--spacing(2.5)] border-0 bg-secondary whitespace-nowrap text-primary hover:bg-primary/15"
                disabled={friendBusyIds.has(user.id)}
                onClick={() => onFriend(user)}><UserPlus size={15} aria-hidden="true" /><span className="text-[length:var(--text-xs)] font-[720]">{trUi("contacts.addFriend")}</span></button>
            </article>
          ))}
        </div>
      </section>
      {communityCard}
      <FeedDiscoverCard />
      <SocialEventsPanel request={request} />
    </aside>
  )
}