import { useEffect } from 'react'
import { useNavigate } from 'react-router-dom'
import { useUiTranslation } from '@/shared/i18n/locale'
import { useScopedState } from '../../../shared/hooks/useScopedState'
import { useSession } from '../../../shared/context/SessionContext'
import type { ApiRequest } from '../../../shared/types/api'
import { Button } from '../../../shared/ui/button'
import UserAvatar from '../../../shared/ui/UserAvatar'

export default function ContactCardMessage({ username, request }: { username: string; request: ApiRequest }) {
  const trUi = useUiTranslation()
  const navigate = useNavigate()
  const { session } = useSession()
  const [displayName, setDisplayName] = useScopedState(username, '')

  useEffect(() => {
    const controller = new AbortController()
    void request(`/api/users/${encodeURIComponent(username)}/profile`, { signal: controller.signal })
      .then(response => response.ok ? response.json() : null)
      .then((data: { displayName?: unknown } | null) => {
        if (!controller.signal.aborted && typeof data?.displayName === 'string') setDisplayName(data.displayName)
      })
      .catch(() => undefined)
    return () => controller.abort()
  }, [request, username, setDisplayName])

  const name = displayName.trim() || username
  const own = session.user.username.toLowerCase() === username.toLowerCase()
  return (
    <div className="grid w-64 max-w-full gap-2 rounded-ui-md border border-border bg-card p-3 text-foreground">
      <span className="text-xs text-muted-foreground">{trUi('chat.contactCard')}</span>
      <div className="flex min-w-0 items-center gap-3">
        <UserAvatar name={name} username={username} size="lg" />
        <div className="min-w-0">
          <strong className="block truncate">{name}</strong>
          <span className="block truncate text-sm text-muted-foreground">@{username}</span>
        </div>
      </div>
      {!own && (
        <Button variant="secondary" size="sm" onClick={() => navigate(`/?connect=${encodeURIComponent(username)}`)}>
          {trUi('chat.contactCardView')}
        </Button>
      )}
    </div>
  )
}
