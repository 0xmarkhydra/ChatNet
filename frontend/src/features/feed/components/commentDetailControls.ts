import { createContext, type ReactNode } from 'react'
import type { FeedComment } from '../commentTypes'

export type ThreadItemVariant = 'ancestor' | 'focused' | 'reply'
export type CommentDetailControlValue = { sort: ReactNode; openActivity: (comment: FeedComment) => void }
export const CommentDetailControls = createContext<CommentDetailControlValue | null>(null)
