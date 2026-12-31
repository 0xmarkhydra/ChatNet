import { describe, expect, it } from 'vitest'
import { createUiTranslator } from '@/shared/i18n/locale'
import { buildNotificationItems, countUnreadNotificationItems, countUnreadNotificationSources, filterNotificationItems, groupNotificationItems, type NotificationItem } from './notification-items'

const items: NotificationItem[] = [
  { key: 'friend:1', kind: 'friend', name: 'An', subtitle: 'đã gửi lời mời kết bạn', date: '', friend: { direction: 'incoming', status: 'pending' } as NonNullable<NotificationItem['friend']> },
  { key: 'chat:2', kind: 'message', name: 'Nhóm', subtitle: 'có 2 tin nhắn chưa đọc', date: '', conversation: { unreadCount: 2 } as NonNullable<NotificationItem['conversation']> },
  { key: 'mention:3', kind: 'mention', name: 'Bình', subtitle: 'đã gắn thẻ bạn', date: '', mention: { id: 3, readAt: '2026-11-13' } as NonNullable<NotificationItem['mention']> },
]

describe('notification presentation helpers', () => {
  it('filters unread items without treating read mentions as unread', () => {
    expect(filterNotificationItems(items, 'unread', '').map(item => item.key)).toEqual(['friend:1', 'chat:2'])
    expect(countUnreadNotificationItems(items)).toBe(2)
  })

  it('applies mention and Vietnamese text filters independently of read state', () => {
    expect(filterNotificationItems(items, 'mentions', '').map(item => item.key)).toEqual(['mention:3'])
    expect(filterNotificationItems(items, 'all', 'nhÓm').map(item => item.key)).toEqual(['chat:2'])
  })
})

describe('activity notifications', () => {
  it('groups related events by target and day without losing individual IDs or unread state', () => {
    const base = { postId: 10, author: 'an', authorDisplayName: 'An', createdAt: '2026-12-04T12:00:00Z' }
    const list = buildNotificationItems([], [], [
      {...base, id: 1, kind: 'reaction'},
      {...base, id: 2, kind: 'reaction', author: 'binh', readAt: '2026-12-04T12:01:00Z'},
      {...base, id: 3, kind: 'reply'},
      {...base, id: 4, kind: 'group_activity', postId: 0, conversationId: 5, activityId: 7},
      {...base, id: 5, kind: 'mention'},
      {...base, id: 6, kind: 'reaction', createdAt: '2026-12-02T12:00:00Z'},
    ])
    expect(countUnreadNotificationItems(list)).toBe(5)
    expect(filterNotificationItems(list, 'mentions', '').map(x => x.key)).toEqual(['mention:5'])
    const days = groupNotificationItems(list)
    expect(days).toHaveLength(2)
    expect(days[0].groups.map(g => g.length)).toEqual([2, 1, 1, 1])
    expect(days[0].groups[0].map(g => g.key)).toEqual(['mention:1', 'mention:2'])
  })
})

describe('notices that are not about a post', () => {
  const base = { postId: 0, author: 'an', authorDisplayName: 'An', createdAt: '2026-12-04T12:00:00Z' }
  const kinds = [
    ['follow', 'follow'], ['event_reminder', 'eventReminder'], ['event_changed', 'eventChanged'],
    ['event_cancelled', 'eventCancelled'], ['travel_invite', 'travelInvite'], ['travel_accepted', 'travelAccepted'],
    ['travel_stage_changed', 'travelStage'], ['moderation_removed', 'moderationRemoved'],
    ['moderation_restored', 'moderationRestored'], ['moderation_kept', 'moderationKept'],
    ['safety_help', 'safetyHelp'], ['safety_safe', 'safetySafe'], ['something_new', 'generic'],
  ] as const
  const orders = [
    ['pending_confirmation', 'orderPending'], ['confirmed', 'orderConfirmed'], ['shipping', 'orderShipping'],
    ['received', 'orderReceived'], ['cancelled', 'orderCancelled'], ['refunded', 'generic'],
  ] as const

  it.each(['vi', 'en', 'zh', 'ja', 'ko'] as const)('has its own sentence in %s, never the tag one', locale => {
    const t = createUiTranslator(locale)
    const list = buildNotificationItems([], [], [
      ...kinds.map(([kind], id) => ({ ...base, id: 100 - id, kind })),
      ...orders.map(([orderStatus], id) => ({ ...base, id: 50 - id, kind: 'order_status', orderStatus })),
    ], t)
    expect(list.map(item => item.subtitle)).toEqual(
      [...kinds, ...orders].map(([, key]) => t(`notifications.${key}Subtitle`)))
    expect(list.map(item => item.subtitle)).not.toContain(t('notifications.mentionSubtitle'))
    expect(filterNotificationItems(list, 'mentions', '')).toEqual([])
    const system = list.filter(item => item.mention?.kind?.startsWith('moderation_'))
    expect(system.map(item => [item.name, item.username])).toEqual(Array(3).fill([t('notifications.moderationTitle'), undefined]))
  })

  it('keeps separate events, trips, orders and followers apart', () => {
    const list = buildNotificationItems([], [], [
      { ...base, id: 1, kind: 'event_changed', eventId: 1 }, { ...base, id: 2, kind: 'event_changed', eventId: 2 },
      { ...base, id: 3, kind: 'event_changed', eventId: 2 }, { ...base, id: 4, kind: 'follow' }, { ...base, id: 5, kind: 'follow' },
    ])
    expect(groupNotificationItems(list)[0].groups.map(group => group.map(item => item.mention!.id))).toEqual([[1], [2, 3], [4], [5]])
  })
})

describe('unread count source projection', () => {
  it('matches visible unread rows for duplicate IDs, equal dates, and unknown activity', () => {
    const date = '2026-12-10'
    const pending = { id: 3, direction: 'incoming', status: 'pending', username: 'a', updatedAt: date } as NonNullable<NotificationItem['friend']>
    const chat = { id: 3, unreadCount: 2, name: 'old', createdAt: date } as NonNullable<NotificationItem['conversation']>
    const mention = { id: 3, author: 'a', postId: 4, authorDisplayName: 'old', createdAt: date }
    const requests = [pending, { ...pending, username: 'new' }, { ...pending, direction: 'outgoing' as const }]
    const conversations = [chat, { ...chat, name: 'new' }, { ...chat, unreadCount: 0 }]
    const mentions = [
      mention, { ...mention, id: 4, kind: 'unknown' as unknown as NonNullable<NotificationItem['mention']>['kind'] },
      { ...mention, authorDisplayName: 'new', readAt: date },
    ]

    const visible = buildNotificationItems(requests, conversations, mentions)
    expect(visible.map(row => row.key)).toEqual(['friend:3', 'chat:3', 'mention:3', 'mention:4'])
    expect(visible.map(row => row.name)).toEqual(['new', 'new', 'new', 'old'])
    expect(countUnreadNotificationSources(requests, conversations, mentions)).toBe(3)
    expect(countUnreadNotificationSources(requests, conversations, mentions)).toBe(countUnreadNotificationItems(visible))
  })

  it('counts unread statuses without accessing display fields', () => {
    const mention = {
      id: 4, postId: 10, author: 'peer', authorDisplayName: 'Peer',
      get createdAt(): string { throw new Error('badge must not read dates') },
      get kind(): NonNullable<NotificationItem['mention']>['kind'] { throw new Error('badge must not resolve labels') },
    }

    expect(countUnreadNotificationSources([], [], [mention])).toBe(1)
    expect(() => buildNotificationItems([], [], [mention])).toThrow('badge must not resolve labels')
  })
})
