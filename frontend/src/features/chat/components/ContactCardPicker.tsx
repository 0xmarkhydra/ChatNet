import { useEffect, useId, useRef } from 'react'
import { Search } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { useScopedState } from '../../../shared/hooks/useScopedState'
import type { ApiRequest } from '../../../shared/types/api'
import { Button } from '../../../shared/ui/button'
import UserAvatar from '../../../shared/ui/UserAvatar'
import { listFriends, type FriendConnection } from '../../contacts'

export default function ContactCardPicker({ request, scope, onSelect, onClose }: {
  request: ApiRequest
  scope: string
  onSelect: (username: string) => void
  onClose: () => void
}) {
  const trUi = useUiTranslation()
  const title = useId()
  const dialog = useRef<HTMLDialogElement>(null)
  const [friends, setFriends] = useScopedState<FriendConnection[] | null>(scope, null)
  const [error, setError] = useScopedState(scope, false)
  const [query, setQuery] = useScopedState(scope, '')
  const [attempt, setAttempt] = useScopedState(scope, 0)

  useEffect(() => {
    const element = dialog.current
    if (element && !element.open) element.showModal()
  }, [])

  useEffect(() => {
    const controller = new AbortController()
    void listFriends(request, controller.signal)
      .then(response => response.ok ? response.json() : Promise.reject(new Error('friends')))
      .then((data: unknown) => {
        if (controller.signal.aborted) return
        if (!Array.isArray(data)) throw new Error('friends')
        setError(false)
        setFriends((data as FriendConnection[]).filter(item => item.status === 'accepted' && !item.blockedByMe && !item.blockedByOther))
      })
      .catch(() => { if (!controller.signal.aborted) setError(true) })
    return () => controller.abort()
  }, [request, attempt, setError, setFriends])

  const needle = query.trim().toLocaleLowerCase()
  const options = (friends ?? []).filter(item =>
    !needle || item.displayName.toLocaleLowerCase().includes(needle) || item.username.toLocaleLowerCase().includes(needle))

  return (
    <dialog ref={dialog} aria-labelledby={title}
      className="fixed inset-0 m-auto w-[calc(100%-2rem)] max-w-md max-h-[calc(100dvh-2rem)] overflow-auto rounded-ui-md border border-border bg-card p-5 text-foreground"
      onCancel={event => { event.preventDefault(); onClose() }}>
      <div className="grid gap-3">
        <h2 id={title} className="text-lg font-semibold">{trUi('chat.contactCardSend')}</h2>
        <label className="flex items-center gap-2 rounded-ui-md border border-border px-3">
          <Search size={18} aria-hidden="true" />
          <input type="search" autoFocus className="min-w-0 flex-1 bg-transparent py-2 outline-none"
            aria-label={trUi('chat.contactCardSearch')} placeholder={trUi('chat.contactCardSearch')}
            value={query} onChange={event => setQuery(event.target.value)} />
        </label>
        <div className="grid max-h-64 gap-1 overflow-auto">
          {options.map(item => (
            <Button key={item.id} variant="ghost" className="w-full justify-start overflow-hidden"
              onClick={() => onSelect(item.username)}>
              <UserAvatar name={item.displayName || item.username} username={item.username} size="sm" />
              <span className="truncate">{item.displayName || item.username}</span>
            </Button>
          ))}
          {friends === null && !error && <p role="status" className="text-sm text-muted-foreground">{trUi('common.loading')}</p>}
          {friends !== null && options.length === 0 && <p className="text-sm text-muted-foreground">{trUi('chat.contactCardEmpty')}</p>}
          {error && (
            <>
              <p role="alert" className="text-sm text-destructive">{trUi('chat.contactCardLoadError')}</p>
              <Button variant="outline" onClick={() => { setError(false); setAttempt(value => value + 1) }}>{trUi('common.retry')}</Button>
            </>
          )}
        </div>
        <div className="flex justify-end">
          <Button variant="ghost" onClick={onClose}>{trUi('common.cancel')}</Button>
        </div>
      </div>
    </dialog>
  )
}
