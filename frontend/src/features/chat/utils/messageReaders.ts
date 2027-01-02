import type { Message } from '../types'

type ReaderMember = { id: number }

export type DirectDelivery = {
  messageId: number
  status: 'sent' | 'read'
}

export function getLatestDirectDelivery(
  messages: readonly Message[],
  currentUserId: number,
  peerId: number,
): DirectDelivery | null {
  for (let index = messages.length - 1; index >= 0; index -= 1) {
    const message = messages[index]
    if (message.senderId !== currentUserId || message.deleted || message.id <= 0) continue
    return {
      messageId: message.id,
      status: (message.readByUserIds || []).includes(peerId) ? 'read' : 'sent',
    }
  }
  return null
}

export function getLatestGroupReaderIdsByMessage(
  messages: readonly Message[],
  currentUserId: number,
  members: readonly ReaderMember[],
): Map<number, number[]> {
  const markers = new Map<number, number[]>()
  if (messages.length === 0 || members.length === 0) return markers
  const remainingReaderIds = new Set(members.map((member) => member.id))
  remainingReaderIds.delete(currentUserId)
  if (remainingReaderIds.size === 0) return markers

  for (let index = messages.length - 1; index >= 0; index -= 1) {
    const message = messages[index]
    if (message.senderId !== currentUserId || message.deleted || message.id <= 0) continue

    const readerIds: number[] = []
    for (const readerId of message.readByUserIds || []) {
      if (!remainingReaderIds.delete(readerId)) continue
      readerIds.push(readerId)
    }
    if (readerIds.length > 0) {
      markers.set(message.id, readerIds)
      if (remainingReaderIds.size === 0) break
    }
  }

  return markers
}
