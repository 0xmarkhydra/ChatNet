export type GroupChannel = {
  id: number
  conversationId: number
  name: string
  description: string
  unreadCount: number
  lastMessage: string
  lastMessageAt?: string
  lastMessageSender?: string
  lastMessageSenderId?: number
  avatarUrl?: string
  muted?: boolean
}

/** Group unread count is exactly the sum of its individual channel badges. */
export function totalGroupChannelUnread(channels: readonly Pick<GroupChannel, 'unreadCount'>[]): number {
  return channels.reduce((total, channel) => total + channel.unreadCount, 0)
}

export function validGroupChannels(value: unknown, conversationId: number): GroupChannel[] {
  const general: GroupChannel = { id: 0, conversationId, name: 'Thảo luận chung', description: '', unreadCount: 0, lastMessage: '' }
  if (!Array.isArray(value)) return [general]
  const byId = new Map<number, GroupChannel>([[0, general]])
  for (const item of value) {
    if (item && typeof item.id === 'number' && Number.isSafeInteger(item.id) &&
      item.id >= 0 && typeof item.name === 'string' && item.name.trim()) {
      byId.set(item.id, {
        id: item.id, conversationId,
        name: item.name, description: typeof item.description === 'string' ? item.description : '',
        unreadCount: typeof item.unreadCount === 'number' && Number.isFinite(item.unreadCount) ? Math.max(0, Math.floor(item.unreadCount)) : 0,
        lastMessage: typeof item.lastMessage === 'string' ? item.lastMessage : '',
        lastMessageAt: typeof item.lastMessageAt === 'string' ? item.lastMessageAt : undefined,
        lastMessageSender: typeof item.lastMessageSender === 'string' ? item.lastMessageSender : undefined,
        lastMessageSenderId: Number.isSafeInteger(item.lastMessageSenderId) && item.lastMessageSenderId > 0 ? item.lastMessageSenderId : undefined,
        avatarUrl: typeof item.avatarUrl === 'string' ? item.avatarUrl : undefined,
        muted: item.muted === true,
      })
    }
  }
  return [...byId.values()].sort((a, b) => a.id - b.id)
}
/** Custom topics only; General is a virtual topic localized by the client. */
export function inboxTopicNames(channels: readonly Pick<GroupChannel, 'id' | 'name'>[]): string[] {
  return [...channels].filter(channel => channel.id !== 0).sort((a, b) => a.id - b.id).map(channel => channel.name);
}

export function inboxTopicLabel(room: { topicNames?: string[]; lastMessageTopic?: string }, general: string): string {
  const names = room.topicNames ?? (room.lastMessageTopic && room.lastMessageTopic !== 'Thảo luận chung' && room.lastMessageTopic !== general ? [room.lastMessageTopic] : []);
  return [general, ...names].join(', ');
}