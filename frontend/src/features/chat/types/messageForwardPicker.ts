import type { Conversation, Message } from '../types'

export type MessageForwardPickerProps = {
  message: Message
  conversations: Conversation[]
  request: (path: string, init?: RequestInit) => Promise<Response>
  onClose: () => void
  onFeedback: (message: string, kind?: 'success' | 'error' | 'warning' | 'info') => void
}
