type ConversationRow = {
  type: 'direct' | 'group'
  name: string
  otherUsername?: string | null
  otherUserId?: number | null
}

type FriendIdentity = { id: number; username: string }

export function filterGroupConversations<T extends ConversationRow>(
  conversations: readonly T[], normalizedQuery: string,
): T[] {
  return conversations.filter(conversation => conversation.type === 'group'
    && conversation.name.toLocaleLowerCase('vi-VN').includes(normalizedQuery))
}

export function filterOtherContactConversations<T extends ConversationRow>(
  conversations: readonly T[], friends: readonly FriendIdentity[], normalizedQuery: string,
): T[] {
  const usernames = new Set(friends.map(friend => friend.username.toLocaleLowerCase('vi-VN')))
  const userIds = new Set(friends.map(friend => friend.id))
  return conversations.filter(conversation => conversation.type === 'direct'
    && conversation.name.toLocaleLowerCase('vi-VN').includes(normalizedQuery)
    && !(conversation.otherUsername && usernames.has(conversation.otherUsername.toLocaleLowerCase('vi-VN')))
    && !(conversation.otherUserId && userIds.has(conversation.otherUserId)))
}
