import type { MediaAttachment } from '../../shared/utils/media'

export type FeedComment = {
  id: number
  parentId?: number | null
  liked?: boolean
  likes?: number
  author: string
  authorDisplayName?: string
  content: string
  attachments?: MediaAttachment[]
  createdAt: string
  updatedAt?: string | null
}
