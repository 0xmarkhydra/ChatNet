// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import { SessionContext } from '../../../shared/context/SessionContext'
import type { Session } from '../../../shared/types/session'
import NotificationsSection from './NotificationsSection'

it('opens the profile of a new follower and marks the notice as read', () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const host = document.createElement('div')
  const root = createRoot(host)
  const noop = vi.fn()
  const openVisitor = vi.fn(), readPostMention = vi.fn(async () => {}), openMentionPost = vi.fn(async () => {})
  const session: Session = { token: 'test', sessionId: 'a', user: { id: 1, email: 'test@example.com', username: 'me', displayName: 'Me' } }
  try {
    act(() => root.render(<SessionContext.Provider value={{ session, sessionRef: { current: session } }}><NotificationsSection
      actOnFriend={noop} conversations={[]} declineFriendRequest={noop} friendBusyIds={new Set()} friendRequests={[]}
      globalSearch="" openMentionPost={openMentionPost} openVisitor={openVisitor} readPostMention={readPostMention}
      postMentions={[{ id: 5, postId: 0, kind: 'follow', author: 'linh', authorDisplayName: 'Linh', createdAt: '2026-12-20' }]}
      setActiveConversationId={noop} setContactsScreen={noop} setDesktopProfileSettings={noop}
      setProfileTimelineOpen={noop} switchTab={noop}
    /></SessionContext.Provider>))
    act(() => host.querySelector<HTMLButtonElement>('[data-notification-key]')!.click())
    expect(openVisitor).toHaveBeenCalledWith('linh')
    expect(readPostMention).toHaveBeenCalledWith(5)
    expect(openMentionPost).not.toHaveBeenCalled()
  } finally {
    act(() => root.unmount())
    vi.unstubAllGlobals()
  }
})
