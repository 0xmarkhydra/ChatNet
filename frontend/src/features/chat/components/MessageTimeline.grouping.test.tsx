// @vitest-environment jsdom
import { act, createElement } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import MessageTimeline from './MessageTimeline'
import * as grouping from '../utils/messageGrouping'
import * as storyReply from './StoryReplyCard'

vi.mock('../hooks/useChatScrollCoordinator', () => ({ useChatScrollCoordinator: () => undefined }))

type TimelineProps = Parameters<typeof MessageTimeline>[0]
function timelineFixture(overrides: Partial<TimelineProps> = {}): TimelineProps {
  return {
    activeConversation: { id: 1, type: 'group' },
    activeConversationId: 1,
    selectedChannelId: 0,
    conversationBlocked: true,
    session: { sessionId: 'fixture', user: { id: 1 } },
    groupActivities: { activities: [], error: '' },
    visibleMessages: [],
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
    ...overrides,
  } as unknown as TimelineProps
}

it('reuses group positions on unrelated renders and refreshes every grouping input', async () => {
  const host = document.createElement('div')
  const root = createRoot(host)
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const project = vi.spyOn(grouping, 'getMessageGroupPositions')
  const messages = [1, 2, 3].map(id => ({
    id, createdAt: `2026-12-16T10:0${id}:00Z`, text: 'Message ' + id, senderId: 1, reactions: [],
  }))
  const props = timelineFixture({ visibleMessages: messages as unknown as TimelineProps['visibleMessages'] })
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

it('reuses story references and queued rows without retaining blocked or other-room references', async () => {
  const host = document.createElement('div')
  const root = createRoot(host)
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.spyOn(document, 'visibilityState', 'get').mockReturnValue('visible')
  vi.spyOn(navigator, 'onLine', 'get').mockReturnValue(true)
  const provider = vi.spyOn(storyReply, 'StoryReplyPreviewProvider')
  const messages = [
    { id: 1, replyToStoryId: 29 }, { id: 2, replyToStoryId: 29 },
    { id: 3, replyToStoryId: 30, deleted: true },
    { id: 4, replyToStoryId: -1 }, { id: 5, replyToStoryId: 1.5 },
  ].map(message => ({ ...message, createdAt: '2026-12-16T10:00:00Z', text: 'Message', senderId: 1, reactions: [] }))
  const queued = [
    { clientId: 'a', conversationId: 1, replyToStoryId: 31 },
    { clientId: 'b', conversationId: 1, replyToStoryId: 29 },
    { clientId: 'c', conversationId: 2, replyToStoryId: 40 },
    { clientId: 'd', conversationId: 1, channelId: 2 },
  ].map(item => ({ ...item, text: item.clientId, attachments: [], status: 'queued' as const, createdAt: '2026-12-16T10:00:00Z' }))
  const queueFilter = vi.spyOn(queued, 'filter')
  const request = vi.fn(async (_path: string, _init?: RequestInit) => Response.json([]))
  const props = timelineFixture({
    activeConversation: { id: 1, type: 'direct', otherUsername: 'peer' } as TimelineProps['activeConversation'],
    conversationBlocked: false,
    visibleMessages: messages as unknown as TimelineProps['visibleMessages'],
    chatOutbox: queued,
    apiFetch: request,
  })
  const ids = () => provider.mock.calls.at(-1)?.[0].ids
  const pending = () => Array.from(host.querySelectorAll('.chat-outbox-message .message-selectable-text'), row => row.textContent)
  const render = async (next = props) => { await act(async () => root.render(createElement(MessageTimeline, next))) }
  try {
    await render()
    const before = ids()
    expect(before).toEqual([29, 31])
    expect(pending()).toEqual(['a', 'b'])
    expect(queueFilter).toHaveBeenCalledTimes(1)
    expect(request).toHaveBeenCalledTimes(1)
    expect(request.mock.calls[0]?.[0]).toBe('/api/stories/references?ids=29,31')
    for (let i = 0; i < 20; i++) await render({ ...props, chatOnline: i % 2 === 0 })
    expect(ids()).toBe(before)
    expect(queueFilter).toHaveBeenCalledTimes(1)
    expect(request).toHaveBeenCalledTimes(1)

    await render({ ...props, conversationBlocked: true })
    expect(ids()).toEqual([])
    expect(request).toHaveBeenCalledTimes(1)
    await render({ ...props, activeConversation: { ...props.activeConversation, type: 'group' }, conversationBlocked: false })
    expect(ids()).toEqual([])
    expect(request).toHaveBeenCalledTimes(1)

    const room2 = { ...props, activeConversationId: 2, activeConversation: { ...props.activeConversation, id: 2 }, visibleMessages: [] }
    await render(room2)
    expect(ids()).toEqual([40])
    expect(pending()).toEqual(['c'])
    expect(request.mock.calls.at(-1)?.[0]).toBe('/api/stories/references?ids=40')

    await render({ ...props, selectedChannelId: 2, visibleMessages: [] })
    expect(ids()).toEqual([])
    expect(pending()).toEqual(['d'])

    const refreshed = [...queued, { ...queued[0], clientId: 'e', text: 'e', replyToStoryId: 32 }]
    await render({ ...props, chatOutbox: refreshed })
    expect(ids()).toEqual([29, 31, 32])
    expect(pending()).toEqual(['a', 'b', 'e'])
    expect(request.mock.calls.at(-1)?.[0]).toBe('/api/stories/references?ids=29,31,32')
  } finally {
    await act(async () => root.unmount())
    vi.restoreAllMocks()
    vi.unstubAllGlobals()
  }
})
