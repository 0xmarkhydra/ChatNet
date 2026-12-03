import type { ComponentProps } from 'react'
import ConversationActionDialog from './ConversationActionDialog'
import MessageActionDialog from './MessageActionDialog'
import { GroupActivityDialog } from './GroupActivities'
import type { Conversation, Message } from '../types'

type ConversationAction = Omit<ComponentProps<typeof ConversationActionDialog>, 'activeConversationAction'> & {
  id: number | null
  candidates: readonly Conversation[][]
}
type GroupAction = ComponentProps<typeof GroupActivityDialog> & {
  groupId: number | null
  viewedId: number | null
}
type MessageAction = Omit<ComponentProps<typeof MessageActionDialog>, 'activeMessageAction'> & {
  id: number | null
  messages: Message[]
}

export default function ChatActionDialogs({ conversation, group, message }: {
  conversation: ConversationAction
  group: GroupAction
  message: MessageAction
}) {
  const { id: conversationId, candidates, ...conversationProps } = conversation
  const { groupId, viewedId, ...groupProps } = group
  const { id: messageId, messages, ...messageProps } = message
  const selectedConversation = conversationId
    ? candidates.flat().find(item => item.id === conversationId)
    : undefined
  const selectedMessage = messageId ? messages.find(item => item.id === messageId) : undefined

  return (
    <>
      {selectedConversation && <ConversationActionDialog {...conversationProps} activeConversationAction={selectedConversation} />}
      {groupId !== null && (groupProps.kind !== null || viewedId !== null) && (
        <GroupActivityDialog key={`${groupId}-${groupProps.kind || 'view'}-${viewedId ?? ''}`} {...groupProps} />
      )}
      {selectedMessage && <MessageActionDialog {...messageProps} activeMessageAction={selectedMessage} />}
    </>
  )
}
