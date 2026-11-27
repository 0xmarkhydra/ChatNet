import PostLocationTag from './PostLocationTag'
import type { ReactNode } from 'react'

import UserAvatar from '../../../shared/ui/UserAvatar'
import { Heart, MessageCircle, ThumbsUp } from 'lucide-react'
import type { Post } from '../types'
import type { ToastKind } from '../../../shared/utils/toast'
import FeedPostActions from './FeedPostActions'
import FeedLikeButton from './FeedLikeButton'
import FeedRepostAction from './FeedRepostAction'
import { compactPostActionClassName, formatPostActionCount } from './postCompactActions'

function relativeDate(value: string): string {
  const parsed = Date.parse(value)
  if (!Number.isFinite(parsed)) return value
  const minutes = Math.max(0, Math.floor((Date.now() - parsed) / 60000))
  if (minutes < 1) return 'Vừa xong'
  if (minutes < 60) return `${minutes} phút trước`
  if (minutes < 1440) return `${Math.floor(minutes / 60)} giờ trước`
  if (minutes < 10080) return `${Math.floor(minutes / 1440)} ngày trước`
  return new Date(parsed).toLocaleDateString('vi-VN')
}

type PostActions = {
  apiFetch: (path: string, init?: RequestInit) => Promise<Response>
  syncFeedPost: (post: Post) => void
  removeFeedPost: (id: number) => void
  setNotice: (text: string, kind?: ToastKind) => void
  onShareToChat?: (url: string) => void
  onRepostChanged?: () => void
}

export function PostCardHeader({
  post, authorLabel, name, onAuthorOpen, onEditPost, openPost, ...actions
}: PostActions & {
  post: Post
  authorLabel: string
  name: string
  onAuthorOpen?: (username: string) => void
  onEditPost?: (post: Post) => void
  openPost: () => void
}) {
  return (
    <header className="feed-post-header post-card-header flex w-full min-w-0 items-start gap-[9px]">
      <UserAvatar username={post.author} name={authorLabel} className="avatar size-10! basis-10! shrink-0! rounded-full! bg-none! bg-secondary! text-primary!" />
      <div className="feed-post-author flex min-h-10 min-w-0 flex-1 items-start justify-between gap-2">
        <div className="grid min-w-0 flex-1 grid-cols-[minmax(0,1fr)] gap-[3px]">
          <strong className="block! truncate! text-base! font-bold! text-[#142443]!">
            {onAuthorOpen ? <button type="button" className="visitor-name-link" onClick={() => onAuthorOpen(post.author)}>{authorLabel}</button> : authorLabel}
          </strong>
          {post.repostKind && <span className="block text-sm text-muted-foreground">{post.repostKind === 'quick' ? 'Đã đăng lại' : 'Đã trích dẫn'}</span>}
          <small className="block! text-xs! text-[#7889aa]!">
            <button type="button" className="feed-post-open-date" aria-label="Mở bài viết" onClick={openPost}>{relativeDate(post.createdAt)}</button>
            {' · '}{post.visibility === 'private' ? 'Chỉ mình tôi' : post.visibility === 'friends' ? 'Bạn bè' : 'Công khai'}
          </small>
          <PostLocationTag post={post} />
        </div>
        <FeedPostActions
          onEdit={post.repostKind === 'quick' ? undefined : onEditPost}
          post={post}
          mine={post.author === name}
          request={actions.apiFetch}
          onUpdated={actions.syncFeedPost}
          onDeleted={(id) => { actions.removeFeedPost(id); if (post.repostKind) actions.onRepostChanged?.() }}
          onFeedback={(text, kind) => actions.setNotice(text, kind || 'success')}
        />
      </div>
    </header>
  )
}

function PostReactionSummary({ post, onReactionUsers }: {
  post: Post
  onReactionUsers?: (post: Post) => void
}) {
  if (!post.likes || !onReactionUsers) return null
  const reactions = [...(post.reactions ?? [])].filter(reaction => reaction.count > 0)
    .sort((a, b) => b.count - a.count).slice(0, 3)
  const icons = reactions.length ? reactions.map(reaction => reaction.emoji) : ['👍']
  return (
    <button type="button" className="ml-auto inline-flex! min-h-control-touch! shrink-0 items-center justify-end gap-0.5 border-0! bg-transparent! px-0! py-0! cursor-pointer focus-visible:outline-2 focus-visible:outline-ring"
      aria-label={`Xem ${post.likes} người bày tỏ cảm xúc`} onClick={() => onReactionUsers(post)}>
      {icons.map(emoji => (
        <span key={emoji} aria-hidden="true" className={`grid size-5 shrink-0 place-items-center rounded-full text-ui-label leading-none ${emoji === '👍' ? 'bg-primary text-primary-foreground' : emoji === '❤️' ? 'bg-danger text-white' : 'bg-transparent'}`}>
          {emoji === '👍' ? <ThumbsUp size={12} fill="currentColor" /> : emoji === '❤️' ? <Heart size={12} fill="currentColor" /> : emoji}
        </span>
      ))}
    </button>
  )
}

export function PostCardToolbar({
  post, busy, like, discussion, openPost, onReactionUsers, ...actions
}: PostActions & {
  post: Post
  busy: boolean
  like: (post: Post, emoji?: string) => Promise<void>
  discussion?: ReactNode
  onReactionUsers?: (post: Post) => void
  openPost: () => void
}) {
  return (
    <>
      <div data-slot="post-compact-actions" className="flex min-w-0 flex-wrap items-center gap-x-2 gap-y-0 px-3! app-desktop:gap-x-4 app-desktop:px-4!">
        <FeedLikeButton post={post} busy={busy} count={post.likes ?? 0} onLike={(emoji) => void like(post, emoji)} />
        <button type="button" className={`post-detail-trigger ${compactPostActionClassName}`}
          aria-label="Mở bài viết để bình luận" onClick={openPost}>
          <MessageCircle size={18} aria-hidden="true" /><span>{formatPostActionCount(post.comments?.length ?? 0)}</span>
        </button>
        <FeedRepostAction compact post={post} request={actions.apiFetch} onUpdated={actions.syncFeedPost} onRemoved={actions.removeFeedPost}
          onChanged={actions.onRepostChanged} onShareToChat={actions.onShareToChat} onFeedback={actions.setNotice} />
        <PostReactionSummary post={post} onReactionUsers={onReactionUsers} />
      </div>
      {discussion && (
        <section className="feed-inline-comments" aria-label="Ô viết bình luận">
          {discussion}
        </section>
      )}
    </>
  )
}