export const feedNotificationUpdatedEvent = 'chatnet:feed-notification-updated'

export function dispatchFeedRealtimeUpdate(type: string, target: EventTarget): boolean {
  if (type !== 'feed.notification.updated') return false
  target.dispatchEvent(new Event(feedNotificationUpdatedEvent))
  return true
}
