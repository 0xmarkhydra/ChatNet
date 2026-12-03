import { useEffect } from 'react'
import { useLocation, useNavigate } from 'react-router-dom'
import { useLatest } from '../../shared/hooks/useLatest'
import { inviteRouteTarget } from './inviteDeepLink'
import { notificationRouteTarget } from './notificationDeepLink'

export function useAuthedDeepLinks({ token, ownUsername, openVisitor, openMessage }: {
  token: string
  ownUsername: string
  openVisitor: (username: string, returnTo: string) => void
  openMessage: (conversationId: number, messageId: number | null) => void
}) {
  const location = useLocation()
  const navigate = useNavigate()
  const handlers = useLatest({ openVisitor, openMessage })

  useEffect(() => {
    if (!token) return
    const target = inviteRouteTarget(location)
    if (!target) return
    const returnTo = target.to.pathname + target.to.search + target.to.hash
    navigate(target.to, { replace: true, state: location.state })
    if (target.username.toLocaleLowerCase('vi-VN') !== ownUsername.toLocaleLowerCase('vi-VN')) {
      handlers.current.openVisitor(target.username, returnTo)
    }
  }, [token, ownUsername, location, navigate, handlers])

  useEffect(() => {
    if (!token) return
    const target = notificationRouteTarget(location)
    if (!target) return
    if (target.conversationId !== null) {
      handlers.current.openMessage(target.conversationId, target.messageId)
    }
    navigate(target.to, { replace: true, state: location.state })
  }, [token, location, navigate, handlers])
}
