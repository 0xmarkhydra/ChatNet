import { expect, it } from 'vitest'
import { buildNotificationItems, groupNotificationItems } from './notification-items'

it('labels trip invites and keeps different trips apart', () => {
  const invite = (id: number, tripId: string) => ({ id, postId: 0, kind: 'travel_invite' as const, tripId, author: 'linh', authorDisplayName: 'Linh', createdAt: '2026-12-25T01:00:00Z' })
  const items = buildNotificationItems([], [], [invite(1, 'a'), invite(2, 'b')])
  expect(items[0].subtitle).toBe('đã mời bạn vào một chuyến đi')
  expect(groupNotificationItems(items)[0].groups).toHaveLength(2)
})
