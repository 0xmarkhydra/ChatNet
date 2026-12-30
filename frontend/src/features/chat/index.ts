// Stable type contracts for consumers outside the chat feature.
export type { Conversation, GroupMember, Message, MessageDraft, MessageReaction, NewChatMode, PinnedMessage, RealtimeEvent } from './types'
export { default as GroupAvatarEditor } from './components/GroupAvatarEditor'
export { default as ConversationAvatar } from './components/ConversationAvatar'
export { enqueueChatMessage } from './lib/chatOutbox'
export { createDirectConversation } from './api/conversations'
export { getConversationEncryptionStatus } from './api/messages'
export type { QueuedChatMessage } from './lib/chatOutbox'
export { createGroupConversation } from './api/conversations'
export { joinPublicGroup, updateCommunity, loadCommunityBoard, listCommunityBoards } from './api/community'
export { removeGroupMember } from './api/groups'
export type { CommunityMetadata } from './hooks/useCommunityDiscovery'
export {
  defaultStickerPacks,
  resolvePackName,
  resolveStickerImage,
  resolveStickerLabel,
  type CatalogSticker,
  type StickerPack,
} from './utils/soviStickers'
