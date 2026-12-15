import { useEffect } from 'react'
import { useLocation, useNavigate } from 'react-router-dom'
import { useLatest } from '../../shared/hooks/useLatest'
import type { useAppChatSearchState } from '../hooks/useAppChatSearchState'
import { inviteRouteTarget } from './inviteDeepLink'
import { notificationRouteTarget } from './notificationDeepLink'

export function useAuthedDeepLinks({ token, ownUsername, openVisitor, chat, setDesktopSection, setActiveConversationId }: {
  token: string
  ownUsername: string
  openVisitor: (username: string, returnTo: string) => void
  chat: Pick<ReturnType<typeof useAppChatSearchState>, 'setChatSearchJump' | 'nextChatSearchJumpRevision'>
  setDesktopSection: (section: null) => void
  setActiveConversationId: (id: number) => void
}) {
  const location = useLocation()
  const navigate = useNavigate()
  const handlers = useLatest({ openVisitor, chat, setDesktopSection, setActiveConversationId })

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
      const { chat, setDesktopSection, setActiveConversationId } = handlers.current
      setDesktopSection(null)
      chat.setChatSearchJump(target.messageId === null ? null : {
        conversationId: target.conversationId, messageId: target.messageId, revision: chat.nextChatSearchJumpRevision(),
      })
      setActiveConversationId(target.conversationId)
    }
    navigate(target.to, { replace: true, state: location.state })
  }, [token, location, navigate, handlers])
}
