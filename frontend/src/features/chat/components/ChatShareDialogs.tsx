import type { ComponentProps } from 'react'
import { useApi } from '../../../shared/context/ApiContext'
import { useNotice } from '../../../shared/context/NoticeContext'
import { useSession } from '../../../shared/context/SessionContext'
import type { ChatShareTarget } from '../hooks/useChatPanelState'
import type { Conversation } from '../types'
import MessageForwardPicker from './MessageForwardPicker'
import SharedPostLinkPicker from './SharedPostLinkPicker'

export default function ChatShareDialogs({
  target, conversations, hasMore, loadingMore, loadMore, uploadFiles, onDismiss, onOpenConversation, onPostSent,
}: {
  target: ChatShareTarget | null
  conversations: Conversation[]
  hasMore: boolean
  loadingMore: boolean
  loadMore: () => Promise<void>
  uploadFiles: ComponentProps<typeof MessageForwardPicker>['uploadFiles']
  onDismiss: (target: ChatShareTarget) => void
  onOpenConversation: (id: number) => void
  onPostSent: (destinationName: string) => void
}) {
  const { session } = useSession()
  const { apiFetch } = useApi()
  const { setNotice } = useNotice()
  if (!target) return null
  const close = () => onDismiss(target)
  if (target.kind === 'post') {
    return (
      <SharedPostLinkPicker
        key={session.sessionId + ':' + target.url}
        url={target.url}
        conversations={conversations}
        hasMore={hasMore}
        loadingMore={loadingMore}
        onLoadMore={() => void loadMore()}
        request={apiFetch}
        onClose={close}
        onOpenChat={id => { close(); onOpenConversation(id) }}
        onSent={onPostSent}
      />
    )
  }
  return (
    <MessageForwardPicker
      key={session.sessionId + ':' + target.message.id}
      message={target.message}
      conversations={conversations}
      request={apiFetch}
      uploadFiles={uploadFiles}
      onClose={close}
      onFeedback={setNotice}
    />
  )
}
