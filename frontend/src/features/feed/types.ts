import type { PlaceLabel } from '@/shared/api/places'
import type { MediaAttachment } from '../../shared/utils/media'

export type CommentSortOrder = 'newest' | 'oldest' | 'engagement'

export type FeedComment = {
  replyCount?: number
  threadReplyCount?: number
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

export const FEED_PAGE_SIZE = 15

export type PublishLocation = { latitude: number; longitude: number; accuracy: number; capturedAt: string; placeName?: string }

export type CommunityDestination = { id: number; name: string }

export type Post = {
  place?: PlaceLabel
  recommendationOrder?: number
  recommendationScore?: number
  topics?: string[]
  topic?: string
  topicKey?: string
  communityId?: number
  communityName?: string
  publishLocation?: PublishLocation
  photoSource?: 'camera' | 'library'
  cameraCapturedAt?: string
  id: number
  author: string
  authorDisplayName?: string
  content: string
  likes: number
  liked: boolean
  myReaction?: string
  reactions?: { emoji: string; count: number }[]
  comments: FeedComment[]
  commentCount?: number
  attachments?: MediaAttachment[]
  visibility?: 'public' | 'friends' | 'private'
  background?: string
  updatedAt?: string
  saved?: boolean
  repostKind?: 'quick' | 'quote'
  originalPost?: Pick<Post, 'id' | 'author' | 'authorDisplayName' | 'content' | 'attachments'>
  repostCount?: number
  myRepostId?: number
  createdAt: string
}

export type StoryBackground = 'berry' | 'indigo' | 'teal' | 'sunset'

export type StoryMusic = { provider: 'jamendo'; trackId: string; title: string; artist: string; start: number; duration: number }
export type MediaStoryInput = { file: File; music?: StoryMusic }
export type TextStoryInput = { text: string; background: StoryBackground }

export type StoryEditorDraft = { scene: import('./lib/storyEditorLayers').StoryComposition; music: import('./components/StoryMusicEditor').StoryMusicSelection | null; videoMuted?: boolean }
export type StoryDraft = ({ kind: 'choose' } | { kind: 'media'; file: File; editor?: StoryEditorDraft } | { kind: 'text'; input?: TextStoryInput }) & { storageKey?: string; unconfirmed?: boolean; draftUpdatedAt?: string }

export type PendingStory = { draft: StoryDraft; input: MediaStoryInput | TextStoryInput; status: "posting" | "failed" | "unconfirmed" };

export type PendingStoryView = { status: "posting" | "failed" | "unconfirmed"; percent: number | null; kind: "Ảnh" | "Video" | "Chữ" }

export type Story = {
  id: number
  author: string
  authorDisplayName?: string
  createdAt: string
  expiresAt: string
  music?: StoryMusic
} & (
  | { attachment: MediaAttachment; text?: never; background?: never }
  | (TextStoryInput & { attachment?: never })
)