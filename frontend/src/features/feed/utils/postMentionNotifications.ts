export type PostMentionNotification = {
  id: number
  postId: number
  kind?: 'mention' | 'repost' | 'quote' | 'reaction' | 'comment' | 'reply' | 'group_activity' | 'group_vote'
  conversationId?: number
  activityId?: number
  commentId?: number
  author: string
  authorDisplayName: string
  createdAt: string
  readAt?: string | null
}