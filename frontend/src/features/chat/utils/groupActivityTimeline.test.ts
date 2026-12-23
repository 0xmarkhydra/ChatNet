// @vitest-environment jsdom
import { act, createElement } from 'react'
import { createRoot } from 'react-dom/client'
import { describe, expect, it, vi } from 'vitest'
import MessageTimeline from '../components/MessageTimeline'
import type { GroupActivity, GroupActivityEvent } from '../types/groupActivities'
import { projectGroupActivityTimeline } from './groupActivityTimeline'

vi.mock('../hooks/useChatScrollCoordinator', () => ({ useChatScrollCoordinator: () => undefined }))

const at = (hour: number) => '2026-12-16T' + String(hour).padStart(2, '0') + ':00:00Z'
const createEvent = (id: number, hour: number, activityId = id): GroupActivityEvent => ({
  id, activityId, kind: 'created', actorName: 'An', createdAt: at(hour),
})
const createActivity = (id: number, title: string): GroupActivity => ({
  id, kind: 'note', title, body: title, options: [], counts: [], myVote: null, creatorName: 'An', createdAt: at(1),
})

describe('group activity timeline projection', () => {
  it.each([
    { name: 'empty', times: [] },
    { name: 'monotonic with ties', times: [at(1), at(1), at(2), at(4)] },
    { name: 'nonmonotonic', times: [at(2), at(1), at(4), at(2)] },
    { name: 'different ISO offsets', times: [at(2), '2026-12-16T03:00:00+05:00', at(4)] },
  ])('matches the previous lexical predicates for $name messages', ({ times }) => {
    const messages = times.map(createdAt => ({ createdAt }))
    const events = [createEvent(1, 3), createEvent(2, 1), createEvent(3, 0), createEvent(4, 5), createEvent(5, 1)]
    const earlier = createActivity(1, 'First')
    const activities = [earlier, createActivity(1, 'Second'), createActivity(2, 'Different')]

    const result = projectGroupActivityTimeline(messages, events, activities)
    messages.forEach((message, index) => {
      const expected = events.filter(event => event.createdAt <= message.createdAt
        && (index === 0 || event.createdAt > messages[index - 1].createdAt))
      const selected = result.before.get(index) ?? []
      expect(selected).toHaveLength(expected.length)
      expected.forEach((event, position) => expect(selected[position]).toBe(event))
    })
    const expectedTail = events.filter(event => !messages.length || event.createdAt > messages[messages.length - 1].createdAt)
    expect(result.tail).toHaveLength(expectedTail.length)
    expectedTail.forEach((event, position) => expect(result.tail[position]).toBe(event))
    expect(result.activitiesById.get(1)).toBe(earlier)
    expect(result.activitiesById.get(3)).toBeUndefined()
  })

  it('renders and opens accessible markers without changing their message order', async () => {
    const host = document.createElement('div')
    const root = createRoot(host)
    vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
    const open = vi.fn()
    const messages = [1, 2].map(id => ({ id, createdAt: at(id), text: 'Message ' + id, senderId: 1, reactions: [] }))
    const props = {
      activeConversation: { id: 1, type: 'group' },
      activeConversationId: 1,
      selectedChannelId: 0,
      conversationBlocked: true,
      session: { sessionId: 'fixture', user: { id: 1 } },
      groupActivities: {
        activities: [createActivity(1, 'Before'), createActivity(2, 'Between'), createActivity(3, 'After'), createActivity(1, 'Duplicate')],
        error: '',
      },
      visibleMessages: messages,
      sortedGroupActivityEvents: [createEvent(1, 0), createEvent(2, 2), createEvent(3, 3), createEvent(4, 4)],
      setGroupActivityViewedId: open,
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
    try {
      await act(async () => root.render(createElement(MessageTimeline, props)))
      const rows = Array.from(host.querySelectorAll<HTMLElement>('.group-activity-marker, [data-message-id]'))
      expect(rows.map(row => row.dataset.messageId ?? row.querySelector('b')?.textContent))
        .toEqual(['Before', '1', 'Between', '2', 'After'])
      const buttons = rows.filter(row => row instanceof HTMLButtonElement)
      expect(buttons.every(button => button.type === 'button' && button.getAttribute('aria-haspopup') === 'dialog')).toBe(true)
      await act(async () => buttons[1].click())
      expect(open).toHaveBeenCalledWith(2)
      expect(props.apiFetch).not.toHaveBeenCalled()
    } finally {
      await act(async () => root.unmount())
      vi.unstubAllGlobals()
    }
  })
})
