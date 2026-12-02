import type { Dispatch, SetStateAction } from 'react'
import { FeedDiscussion, type DiscussionDraft, type FeedComment } from '../components/FeedDiscussion'
import type { MediaAttachment } from '../../../shared/utils/media'
import type { Post, CommentSortOrder } from '../types'

type Options = {
  sessionId: string
  getCurrentSessionId: () => string | undefined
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

/**
 * Produces FeedDiscussion nodes while keeping editor writes isolated to
 * the session that mounted the presenter. Preserves the original key and callbacks.
 */
export function createFeedDiscussionPresenter({
  sessionId, getCurrentSessionId, sortOrder, pendingComments,
  commentEditors, setCommentEditors, api, token,
  targetLanguage, translationPreferencesLoaded, currentUser,
  addComment, manageFeedComment, reportFeedComment, setCommentLike, uploadCommentMedia, openCommentDetail,
}: Options) {
  return (discussionPost: Post, onAuthorOpen: (username: string) => void, showComments = true, friendUsernames?: ReadonlySet<string>, onOpenPost?: (rootId?: number) => void, initialExpandedRoot?: number, detailCommentId?: number) => (
    <FeedDiscussion
      key={`${discussionPost.id}:${detailCommentId ?? 0}`}
      variant="post-page"
      showComments={showComments}
      postId={discussionPost.id}
      commentCount={discussionPost.commentCount}
      friendUsernames={friendUsernames}
      onOpenPost={onOpenPost}
      initialExpandedRoot={initialExpandedRoot}
      detailCommentId={detailCommentId}
      onOpenComment={openCommentDetail ? comment => openCommentDetail(discussionPost, comment) : undefined}
      sortOrder={sortOrder}
      pending={pendingComments[discussionPost.id]}
      comments={discussionPost.comments || []}
      editor={commentEditors[discussionPost.id] || { replyTo: null, drafts: {} }}
      updateEditor={(editor) => {
        if (getCurrentSessionId() === sessionId) {
          setCommentEditors(current => ({ ...current, [discussionPost.id]: editor }))
        }
      }}
      api={api}
      token={token}
      target={translationPreferencesLoaded ? targetLanguage : ''}
      uploadCommentMedia={uploadCommentMedia}
      submit={(content, parentId, attachments) => attachments?.length ? addComment(discussionPost, content, parentId, attachments) : addComment(discussionPost, content, parentId)}
      currentUser={currentUser}
      postAuthor={discussionPost.author}
      postAuthorDisplayName={discussionPost.authorDisplayName}
      onEdit={(commentId, content) => manageFeedComment(discussionPost, commentId, 'PATCH', content)}
      onDelete={(commentId) => manageFeedComment(discussionPost, commentId, 'DELETE')}
      onReport={reportFeedComment}
      onLike={(commentId, liked) => setCommentLike(discussionPost, commentId, liked)}
      onAuthorOpen={onAuthorOpen}
    />
  )
}