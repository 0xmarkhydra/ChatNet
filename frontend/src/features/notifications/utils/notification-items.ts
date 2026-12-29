import { createUiTranslator } from '@/shared/i18n/locale'
import type { FriendConnection } from '../../contacts'
import type { Conversation } from '../../chat'
import type { PostMentionNotification } from '../../feed'
import { isIncomingFriendRequest, hasUnreadConversation } from './notification-count'

export type NotificationFilter = 'all' | 'unread' | 'mentions'

export type NotificationItem = {
  key: string
  kind: 'friend' | 'message' | 'mention'
  name: string
  subtitle: string
  date: string
  username?: string
  friend?: FriendConnection
  conversation?: Conversation
  mention?: PostMentionNotification
}

/** Read state is owned by the source resource, not by local selection. */
export function isUnreadNotificationItem(item: NotificationItem): boolean {
  if (item.kind === 'mention') return Boolean(item.mention && !item.mention.readAt)
  if (item.kind === 'message') return Boolean(item.conversation && hasUnreadConversation(item.conversation))
  return Boolean(item.friend && isIncomingFriendRequest(item.friend))
}

export function filterNotificationItems(
  items: readonly NotificationItem[], filter: NotificationFilter, search: string,
): NotificationItem[] {
  const term = search.toLocaleLowerCase('vi-VN').trim()
  return items.filter(item => {
    if (filter === 'mentions' && (item.kind !== 'mention' || (item.mention?.kind && !['mention', 'repost', 'quote'].includes(item.mention.kind)))) return false
    if (filter === 'unread' && !isUnreadNotificationItem(item)) return false
    return !term || (item.name + ' ' + item.subtitle).toLocaleLowerCase('vi-VN').includes(term)
  })
}

export function countUnreadNotificationItems(items: readonly NotificationItem[]): number {
  return items.filter(isUnreadNotificationItem).length
}

function uniqueByNotificationId<T extends { id: number }>(items: readonly T[]): T[] {
  // Keep first insertion order and let the last eligible row supply the value.
  return [...new Map(items.map(item => [String(item.id), item])).values()]
}

function selectNotificationSources(
  requests: readonly FriendConnection[],
  conversations: readonly Conversation[],
  mentions: readonly PostMentionNotification[],
) {
  return {
    pending: uniqueByNotificationId(requests.filter(isIncomingFriendRequest)),
    unreadChats: uniqueByNotificationId(conversations.filter(hasUnreadConversation)),
    mentions: uniqueByNotificationId(mentions),
  }
}

export function countUnreadNotificationSources(
  requests: readonly FriendConnection[],
  conversations: readonly Conversation[],
  mentions: readonly PostMentionNotification[],
): number {
  const selected = selectNotificationSources(requests, conversations, mentions)
  return selected.pending.length + selected.unreadChats.length
    + selected.mentions.filter(mention => !mention.readAt).length
}

export function buildNotificationItems(
  requests: readonly FriendConnection[],
  conversations: readonly Conversation[],
  mentions: readonly PostMentionNotification[],
  trUi = createUiTranslator('vi'),
): NotificationItem[] {
  const selected = selectNotificationSources(requests, conversations, mentions)
  const pending: NotificationItem[] = selected.pending.map(friend => ({
    key: 'friend:' + friend.id, kind: 'friend', name: friend.displayName || friend.username,
    subtitle: trUi('notifications.friendSubtitle'), date: friend.updatedAt || '',
    username: friend.username, friend,
  }))
  const unreadChats: NotificationItem[] = selected.unreadChats.map(conversation => ({
    key: 'chat:' + conversation.id, kind: 'message', name: conversation.name,
    subtitle: trUi('notifications.messageSubtitle', { count: conversation.unreadCount }),
    date: conversation.lastMessageAt || conversation.createdAt || '', conversation,
  }))
  const taggedPosts: NotificationItem[] = selected.mentions.map(mention => ({
    key: 'mention:' + mention.id, kind: 'mention',
    name: mention.authorDisplayName || mention.author,
    subtitle: trUi(activityLabel(mention.kind)),
    date: mention.createdAt, username: mention.author, mention,
  }))
  return [...pending, ...unreadChats, ...taggedPosts].sort((a, b) => (b.date || '').localeCompare(a.date || ''))
}
export function activityLabel(kind: PostMentionNotification['kind']) {
  switch (kind) {
    case 'repost': return 'notifications.repostSubtitle'
    case 'quote': return 'notifications.quoteSubtitle'
    case 'reaction': return 'notifications.reactionSubtitle'
    case 'comment': return 'notifications.commentSubtitle'
    case 'reply': return 'notifications.replySubtitle'
    case 'group_activity': return 'notifications.groupActivitySubtitle'
    case 'group_vote': return 'notifications.groupVoteSubtitle'
    case 'travel_invite': return 'notifications.tripInviteSubtitle'
    case 'travel_accepted': return 'notifications.tripAcceptedSubtitle'
    case 'travel_stage_changed': return 'notifications.tripChangedSubtitle'
    default: return 'notifications.mentionSubtitle'
  }
}

// Related events share a day and target, while each retains its server ID.
export function groupNotificationItems(items: readonly NotificationItem[]) {
  const days = new Map<string, Map<string, NotificationItem[]>>()
  for (const item of items) {
    const date = new Date(item.date)
    const day = Number.isNaN(date.getTime()) ? '' : date.toDateString()
    let groups = days.get(day)
    if (!groups) { groups = new Map(); days.set(day, groups) }
    const activity = item.mention
    const key = activity && activity.kind && activity.kind !== 'mention'
      ? `${activity.kind}:${activity.conversationId || activity.tripId || activity.postId}:${activity.activityId || 0}` : item.key
    const group = groups.get(key)
    if (group) group.push(item)
    else groups.set(key, [item])
  }
  return [...days].map(([day, groups]) => ({ day, groups: [...groups.values()] }))
}