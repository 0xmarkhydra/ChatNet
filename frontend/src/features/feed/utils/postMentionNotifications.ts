export type PostMentionNotification = {
  id: number
  /** 0 when the notice is not about a post. */
  postId: number
  /** Server event name; a newer server may send kinds this client does not know. */
  kind?: string
  tripOwnerId?: number
  conversationId?: number
  activityId?: number
  commentId?: number
  eventId?: number
  tripId?: string
  orderId?: number
  orderStatus?: string
  moderationDecisionId?: number
  author: string
  authorDisplayName: string
  createdAt: string
  readAt?: string | null
}