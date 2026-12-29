export type PostMentionNotification = {
  id: number
  postId: number
  kind?: 'mention' | 'repost' | 'quote' | 'reaction' | 'comment' | 'reply' | 'group_activity' | 'group_vote' | 'travel_invite' | 'travel_accepted' | 'travel_stage_changed'
  tripId?: string
  tripOwnerId?: number
  conversationId?: number
  activityId?: number
  commentId?: number
  author: string
  authorDisplayName: string
  createdAt: string
  readAt?: string | null
}