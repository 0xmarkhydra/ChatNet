// @vitest-environment jsdom
import { act, createElement } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import MessageTimeline from './MessageTimeline'
import * as grouping from '../utils/messageGrouping'

vi.mock('../hooks/useChatScrollCoordinator', () => ({ useChatScrollCoordinator: () => undefined }))

it('reuses group positions on unrelated renders and refreshes every grouping input', async () => {
  const host = document.createElement('div')
  const root = createRoot(host)
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const project = vi.spyOn(grouping, 'getMessageGroupPositions')
  const messages = [1, 2, 3].map(id => ({
    id, createdAt: `2026-12-16T10:0${id}:00Z`, text: 'Message ' + id, senderId: 1, reactions: [],
  }))
  const props = {
    activeConversation: { id: 1, type: 'group' },
    activeConversationId: 1,
    selectedChannelId: 0,
    conversationBlocked: true,
    session: { sessionId: 'fixture', user: { id: 1 } },
    groupActivities: { activities: [], error: '' },
    visibleMessages: messages,
    sortedGroupActivityEvents: [],
    setGroupActivityViewedId: vi.fn(),
    apiFetch: vi.fn(),
    messagesScrollRef: { current: null },
    bottomRef: { current: null },
    suppressMessageClick: { current: null },
    messageReaderMembers: [],
    groupMembers: [],
    languageOptions: [],
    effectiveTargetLanguage: 'vi',
    chatOutbox: [],
    translations: {},
    translationOriginals: {},
    manuallyTranslated: {},
    translationPending: {},
    translationFailures: {},
    reactionPreviews: {},
  } as unknown as Parameters<typeof MessageTimeline>[0]
  const positions = () => [...host.querySelectorAll('[data-message-id]')].map(row =>
    [...row.classList].find(name => name.startsWith('message-group-'))?.slice('message-group-'.length) ?? 'single')
  const render = async (next: typeof props) => {
    await act(async () => root.render(createElement(MessageTimeline, next)))
  }

  try {
    await render(props)
    expect(positions()).toEqual(['start', 'middle', 'end'])
    expect(project).toHaveBeenCalledTimes(1)
    for (let i = 0; i < 20; i++) await render({ ...props, chatOnline: i % 2 === 0 })
    expect(project).toHaveBeenCalledTimes(1)

    await render({ ...props, messageGapBefore: 2 })
    expect(positions()).toEqual(['single', 'start', 'end'])
    expect(project).toHaveBeenCalledTimes(2)
    await render({ ...props, unreadMessageId: 3 })
    expect(positions()).toEqual(['start', 'end', 'single'])
    expect(project).toHaveBeenCalledTimes(3)

    const interrupted = { ...props, sortedGroupActivityEvents: [{
      id: 10, activityId: 1, kind: 'created' as const, actorName: 'An', createdAt: '2026-12-16T10:01:30Z',
    }] }
    await render(interrupted)
    expect(positions()).toEqual(['single', 'start', 'end'])
    expect(project).toHaveBeenCalledTimes(4)

    const direct = { ...interrupted, activeConversation: { ...props.activeConversation, type: 'direct' as const } }
    await render(direct)
    expect(positions()).toEqual(['start', 'middle', 'end'])
    expect(project).toHaveBeenCalledTimes(5)
    await render({ ...direct, sortedGroupActivityEvents: [] })
    expect(project).toHaveBeenCalledTimes(5)

    const updated = props.visibleMessages.map((message, index) => index === 1 ? { ...message, senderId: 2 } : message)
    await render({ ...direct, visibleMessages: updated })
    expect(positions()).toEqual(['single', 'single', 'single'])
    expect(project).toHaveBeenCalledTimes(6)
    expect(props.apiFetch).not.toHaveBeenCalled()
  } finally {
    await act(async () => root.unmount())
    project.mockRestore()
    vi.unstubAllGlobals()
  }
})
