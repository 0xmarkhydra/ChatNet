import { describe, expect, it } from 'vitest'
import { buildNotificationItems, countUnreadNotificationItems, filterNotificationItems, groupNotificationItems, type NotificationItem } from './notification-items'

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
