import type { ComponentProps, Dispatch, SetStateAction } from 'react'
import { useSession } from '../../../shared/context/SessionContext'
import { FeedDiscussion, type DiscussionDraft, type FeedComment } from './FeedDiscussion'
import type { MediaAttachment } from '../../../shared/utils/media'
import type { Post, CommentSortOrder } from '../types'
import { parsePostExtras } from '../utils/postExtras'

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
  addComment: (post: Post, content: string, parentId?: number, attachments?: MediaAttachment[]) => Promise<void | FeedComment[]>
  openCommentDetail?: (post: Post, comment: FeedComment) => void
  uploadCommentMedia?: (file: File) => Promise<MediaAttachment[]>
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
  detailCommentId?: number,
]

function discussionProps({
  sortOrder, pendingComments, commentEditors, api, token, targetLanguage,
  translationPreferencesLoaded, currentUser, addComment, manageFeedComment,
  reportFeedComment, setCommentLike, uploadCommentMedia, openCommentDetail,
}: Options, [
  post, onAuthorOpen, showComments = true, friendUsernames, onOpenPost, initialExpandedRoot, detailCommentId,
]: DiscussionArgs): Omit<ComponentProps<typeof FeedDiscussion>, 'updateEditor'> {
  return {
    variant: 'post-page',
    showComments,
    postId: post.id,
    commentCount: post.commentCount,
    friendUsernames,
    onOpenPost,
    initialExpandedRoot,
    detailCommentId,
    onOpenComment: openCommentDetail ? comment => openCommentDetail(post, comment) : undefined,
    sortOrder,
    pending: pendingComments[post.id],
    comments: post.comments || [],
    editor: commentEditors[post.id] || { replyTo: null, drafts: {} },
    api,
    token,
    target: translationPreferencesLoaded ? targetLanguage : '',
    uploadCommentMedia,
    submit: (content, parentId, attachments) => attachments?.length
      ? addComment(post, content, parentId, attachments)
      : addComment(post, content, parentId),
    currentUser,
    postAuthor: post.author,
    postAuthorDisplayName: post.authorDisplayName,
    postContent: parsePostExtras(post.content).caption,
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
        key={discussion[6] === undefined ? postId : `${postId}:${discussion[6]}`}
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
      key={discussion[6] === undefined ? postId : `${postId}:${discussion[6]}`}
      {...discussionProps(options, discussion)}
      updateEditor={editor => {
        if (sessionRef.current?.sessionId === options.sessionId) {
          options.setCommentEditors(current => ({ ...current, [postId]: editor }))
        }
      }}
    />
  )
}