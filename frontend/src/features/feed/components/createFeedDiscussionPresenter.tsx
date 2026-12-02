import type { ComponentProps, Dispatch, SetStateAction } from 'react'
import { useSession } from '../../../shared/context/SessionContext'
import { FeedDiscussion, type DiscussionDraft, type FeedComment } from './FeedDiscussion'
import type { Post, CommentSortOrder } from '../types'

type Options = {
  sessionId: string
  sortOrder: CommentSortOrder
  pendingComments: Record<number, FeedComment>
  commentEditors: Record<number, DiscussionDraft>
  setCommentEditors: Dispatch<SetStateAction<Record<number, DiscussionDraft>>>
  api: string
  token: string
  targetLanguage: string
  translationPreferencesLoaded: boolean
  currentUser: string
  addComment: (post: Post, content: string, parentId?: number) => Promise<void | FeedComment[]>
  manageFeedComment: (post: Post, commentId: number, method: 'PATCH' | 'DELETE', content?: string) => Promise<void | FeedComment[]>
  reportFeedComment: (commentId: number, reason: string) => Promise<void>
  setCommentLike: (post: Post, commentId: number, liked: boolean) => Promise<void | FeedComment[]>
}

type DiscussionArgs = [
  post: Post,
  onAuthorOpen: (username: string) => void,
  showComments?: boolean,
  friendUsernames?: ReadonlySet<string>,
  onOpenPost?: (rootId?: number) => void,
  initialExpandedRoot?: number,
]

function discussionProps({
  sortOrder, pendingComments, commentEditors, api, token, targetLanguage,
  translationPreferencesLoaded, currentUser, addComment, manageFeedComment,
  reportFeedComment, setCommentLike,
}: Options, [
  post, onAuthorOpen, showComments = true, friendUsernames, onOpenPost, initialExpandedRoot,
]: DiscussionArgs): Omit<ComponentProps<typeof FeedDiscussion>, 'updateEditor'> {
  return {
    variant: 'post-page',
    showComments,
    postId: post.id,
    commentCount: post.commentCount,
    friendUsernames,
    onOpenPost,
    initialExpandedRoot,
    sortOrder,
    pending: pendingComments[post.id],
    comments: post.comments || [],
    editor: commentEditors[post.id] || { replyTo: null, drafts: {} },
    api,
    token,
    target: translationPreferencesLoaded ? targetLanguage : '',
    submit: (content, parentId) => addComment(post, content, parentId),
    currentUser,
    postAuthor: post.author,
    onEdit: (commentId, content) => manageFeedComment(post, commentId, 'PATCH', content),
    onDelete: (commentId) => manageFeedComment(post, commentId, 'DELETE'),
    onReport: reportFeedComment,
    onLike: (commentId, liked) => setCommentLike(post, commentId, liked),
    onAuthorOpen,
  }
}

export function createFeedDiscussionPresenter({
  getCurrentSessionId, ...options
}: Options & { getCurrentSessionId: () => string | undefined }) {
  return (...discussion: DiscussionArgs) => {
    const postId = discussion[0].id
    return (
      <FeedDiscussion
        key={postId}
        {...discussionProps(options, discussion)}
        updateEditor={editor => {
          if (getCurrentSessionId() === options.sessionId) {
            options.setCommentEditors(current => ({ ...current, [postId]: editor }))
          }
        }}
      />
    )
  }
}

export function FeedDiscussionPresenter({ options, discussion }: {
  options: Options
  discussion: DiscussionArgs
}) {
  const { sessionRef } = useSession()
  const postId = discussion[0].id
  return (
    <FeedDiscussion
      key={postId}
      {...discussionProps(options, discussion)}
      updateEditor={editor => {
        if (sessionRef.current?.sessionId === options.sessionId) {
          options.setCommentEditors(current => ({ ...current, [postId]: editor }))
        }
      }}
    />
  )
}
