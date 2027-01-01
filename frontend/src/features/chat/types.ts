import type { MediaAttachment } from '../../shared/utils/media'

export type MessageReaction = {
  emoji: string
  count: number
  mine: boolean
}

export type Message = {
  kind?: string
  id: number
  clientId?: string
  conversationId: number
  channelId?: number
  senderId: number
  sender: string
  senderDisplayName?: string
  text: string
  forwarded?: boolean
  replyToStoryId?: number
  replyToMessageId?: number
  replyToSender?: string
  replyToDisplayName?: string
  replyToText?: string
  editedAt?: string
  deleted?: boolean
  reactions?: MessageReaction[]
  readByUserIds?: number[]
  /** Viewer-specific snapshot from history (zero means no unread messages). */
  firstUnreadMessageId?: number
  translatedText?: string
  translationLanguage?: string
  attachments?: MediaAttachment[]
  createdAt: string
}

export type PinnedMessage = { message: Message; pinnedAt: string }

export type MessageDraft = { text: string; attachments: MediaAttachment[] }
export const emptyDraft: MessageDraft = { text: '', attachments: [] }
export const CHAT_LIST_PAGE_SIZE = 25
export const MESSAGE_PAGE_SIZE = 40

export type Conversation = {
  categoryId?: number
  pinnedAt?: string
  id: number
  type: 'direct' | 'group'
  blockedByMe?: boolean
  blockedByOther?: boolean
  name: string
  otherUserId?: number
  otherUsername?: string
  memberCount: number
  unreadCount: number
  manualUnread?: boolean
  wallpaper?: string
  avatarUrl?: string
  avatarMembers?: string[]
  muted?: boolean

  hasTopics?: boolean
  topicNames?: string[]
  lastMessageTopic?: string
  lastMessageSender?: string
  lastMessageSenderId?: number
  lastMessage: string
  lastMessageAt?: string
  online: boolean
  createdAt: string
}

export type RealtimeEvent = {
  categoryId?: number | null
  type: 'category.updated' | 'privacy.updated' | 'message' | 'message.updated' | 'pins.updated' | 'conversation.created' | 'conversation.updated' | 'conversation.removed' | 'conversation.read' | 'conversation.typing' | 'friend.updated' | 'group.activity' | 'feed.notification.updated' | 'travel.updated'
  travelScope?: 'journal' | 'wishes' | 'private' | 'trips' | 'resources' | 'posts'
  conversationId: number
  message?: Message
  conversation?: Conversation
  readerId?: number
  lastReadMessageId?: number
  senderId?: number
  displayName?: string
}

export type GroupMember = {
  id: number
  username: string
  displayName: string
  role: 'owner' | 'admin' | 'member'
  online: boolean
}

export type NewChatMode = 'none' | 'friends' | 'direct' | 'group'

export type ConversationEncryptionMode = 'legacy' | 'pending' | 'e2ee'
