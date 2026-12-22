import { communityPath } from '@/shared/utils/communityPath'
import { Link } from 'react-router-dom'
import { useUiTranslation, useUiLocale, formatUiRelativeTime } from '@/shared/i18n/locale'
import PostTopicLinks from './PostTopicLinks'
import PostLocationTag from './PostLocationTag'
import { PublicPostSnapBadge } from './PublicPostSnapBadge'
import PostExtrasView from './PostExtrasView'
import { parsePostExtras } from '../utils/postExtras'
import { postLocationTags } from '../utils/publicPostLocation'
import type { ReactNode } from 'react'

import UserAvatar from '../../../shared/ui/UserAvatar'
import { Heart, MessageCircle, ThumbsUp } from 'lucide-react'
import type { Post } from '../types'
import type { ToastKind } from '../../../shared/utils/toast'
import FeedPostActions from './FeedPostActions'
import FeedLikeButton from './FeedLikeButton'
import FeedRepostAction from './FeedRepostAction'
import { compactPostActionClassName, formatPostActionCount, threadPostActionClassName } from './postCompactActions'

type PostActions = {
  apiFetch: (path: string, init?: RequestInit) => Promise<Response>
  syncFeedPost: (post: Post) => void
  removeFeedPost: (id: number) => void
  setNotice: (text: string, kind?: ToastKind) => void
  onShareToChat?: (url: string) => void
  onRepostChanged?: () => void
}

export function PostCardHeader({
  layout = 'classic', post, authorLabel, name, onAuthorOpen, onEditPost, openPost, taggedNames, ...actions
}: PostActions & {
  post: Post
  layout?: 'classic' | 'thread'
  authorLabel: string
  taggedNames?: Record<string, string>
  name: string
  onAuthorOpen?: (username: string) => void
  onEditPost?: (post: Post) => void
  openPost: () => void
}) {
  const trUi = useUiTranslation()
  const locale = useUiLocale()
  const hasLocation = postLocationTags(post).length > 0
  const classicDate = layout !== 'thread' && <small className={hasLocation ? "ml-2 inline text-sm text-muted-foreground" : "post-classic-date block text-ui-caption text-muted-foreground"}>
    <button type="button" className="feed-post-open-date inline min-h-0 border-0 bg-transparent p-0 text-inherit hover:underline" aria-label={trUi("common.ui.openPost")} onClick={openPost}>{formatUiRelativeTime(post.createdAt, locale, trUi('feed.justNow'))}</button>
    {' · '}{post.communityId ? trUi('feed.community') : post.visibility === 'private' ? trUi("profile.onlyMe") : post.visibility === 'friends' ? trUi("contacts.friends") : trUi("common.public")}
    <PublicPostSnapBadge post={post} />
  </small>

  return (
    <header className={`${layout === 'thread' ? 'col-start-2 flex min-w-0 items-start gap-2' : 'feed-post-header post-card-header flex w-full min-w-0 items-start gap-[9px]'}${layout === 'thread' || hasLocation ? ' [&_.feed-actions-root]:flex [&_.post-more]:min-h-7' : ''}`}>
      {layout !== 'thread' && <UserAvatar username={post.author} name={authorLabel} className="post-author-avatar size-control-md basis-control-md rounded-full font-black" />}
      <div className={layout === 'thread' ? "grid min-w-0 flex-1 grid-cols-[minmax(0,1fr)_auto] items-start gap-x-2 gap-y-1" : "feed-post-author grid min-h-10 min-w-0 flex-1 grid-cols-[minmax(0,1fr)_auto] items-start gap-x-2 gap-y-1"}>
        <div className="grid min-w-0 flex-1 grid-cols-[minmax(0,1fr)] gap-[3px]">
          <div className="min-w-0 text-base leading-snug [overflow-wrap:anywhere]" data-slot="post-author-line">
            <strong className="inline text-ui-subtitle font-semibold text-foreground">
              {onAuthorOpen ? <button type="button" className="visitor-name-link inline" onClick={() => onAuthorOpen(post.author)}><span className="font-semibold">{authorLabel}</span></button> : authorLabel}
            </strong>
            <PostExtrasView inline hideLocation extras={parsePostExtras(post.content ?? '')} onAuthorOpen={onAuthorOpen} taggedNames={taggedNames} />
            {layout === 'thread' && <button type="button" className="post-thread-date ml-2 inline border-0 bg-transparent p-0 text-muted-foreground" onClick={openPost}><span className="text-ui-body font-normal">{formatUiRelativeTime(post.createdAt, locale, trUi('feed.justNow'))}</span></button>}
            {layout === 'thread' && <PublicPostSnapBadge post={post} />}
            {hasLocation && classicDate}
          </div>
          <PostTopicLinks post={post} />
          {post.communityId && post.communityName && <Link to={communityPath(post.communityId)} className="block text-sm font-medium text-muted-foreground hover:text-primary hover:underline" onClick={event => event.stopPropagation()}>{trUi('feed.community')} · {post.communityName}</Link>}
          {post.repostKind && <span className="block text-sm text-muted-foreground">{trUi(post.repostKind === 'quick' ? 'feed.reposted' : 'feed.quoted')}</span>}
          {!hasLocation && classicDate}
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
        <PostLocationTag post={post} className={layout === 'thread' && post.attachments?.length && !parsePostExtras(post.content ?? '').caption ? 'col-span-2 pb-2' : 'col-span-2'} />
      </div>
    </header>
  )
}

function PostReactionSummary({ post, onReactionUsers }: {
  post: Post
  onReactionUsers?: (post: Post) => void
}) {
  const trUi = useUiTranslation()
  if (!post.likes || !onReactionUsers) return null
  const reactions = [...(post.reactions ?? [])].filter(reaction => reaction.count > 0)
    .sort((a, b) => b.count - a.count).slice(0, 3)
  const icons = reactions.length ? reactions.map(reaction => reaction.emoji) : ['👍']
  return (
    <button type="button" className="post-reaction-summary ml-auto inline-flex min-h-control-touch w-auto flex-none items-center justify-end border-0 bg-transparent p-0 -space-x-1 cursor-pointer focus-visible:outline-2 focus-visible:outline-ring"
      aria-label={trUi("common.ui.viewReactionsCount", { v1: String(post.likes) })} onClick={() => onReactionUsers(post)}>
      {icons.map((emoji, index) => (
        <span key={emoji} aria-hidden="true" className={`relative grid size-6 shrink-0 place-items-center rounded-full ring-1 ring-card text-xl leading-none ${index === 0 ? "z-20" : index === 1 ? "z-10" : "z-0"} ${emoji === '👍' ? 'bg-primary text-primary-foreground' : emoji === '❤️' ? 'bg-danger text-white' : 'bg-transparent'}`}>
          {emoji === '👍' ? <ThumbsUp size={12} fill="currentColor" /> : emoji === '❤️' ? <Heart size={12} fill="currentColor" /> : emoji}
        </span>
      ))}
    </button>
  )
}

export function PostCardToolbar({
  layout = 'classic', post, busy, like, discussion, openPost, onReactionUsers, ...actions
}: PostActions & {
  post: Post
  layout?: 'classic' | 'thread'
  busy: boolean
  like: (post: Post, emoji?: string) => Promise<void>
  discussion?: ReactNode
  onReactionUsers?: (post: Post) => void
  openPost: () => void
}) {
  const trUi = useUiTranslation()
  const locale = useUiLocale()
  const thread = layout === "thread"
  const actionClass = thread ? threadPostActionClassName : compactPostActionClassName
  return (
    <>
      <div data-slot="post-compact-actions" className={layout === 'thread' ? "post-actions-thread justify-start flex w-full min-w-0 flex-wrap items-center gap-x-1 gap-y-0 -ml-1.5 text-muted-foreground" : "post-actions-classic pl-0 pr-ui-3 app-desktop:pr-ui-4 flex w-full min-w-0 flex-nowrap items-center gap-x-0 gap-y-0"}>
        {layout === 'thread' ? <button type="button" className={`${threadPostActionClassName} post-thread-like aria-pressed:text-thread-like`} aria-label={trUi(post.liked || post.myReaction ? 'common.ui.unlikePost' : 'common.ui.likePost')} aria-pressed={Boolean(post.liked || post.myReaction)} disabled={busy}
          onClick={() => void like(post, post.myReaction || (post.liked ? '👍' : '❤️'))}>
          <Heart size={20} fill={post.liked || post.myReaction ? 'currentColor' : 'none'} aria-hidden="true" />{Boolean(post.likes) && <span>{formatPostActionCount(post.likes ?? 0, locale)}</span>}
        </button> : <FeedLikeButton post={post} busy={busy} count={post.likes ?? 0} onLike={(emoji) => void like(post, emoji)} />}
        <button type="button" className={`post-detail-trigger ${actionClass}`}
          aria-label={trUi("common.ui.openPostComment")} onClick={openPost}>
          <MessageCircle size={18} aria-hidden="true" />{Boolean(post.commentCount ?? post.comments?.length) && <span>{formatPostActionCount(post.commentCount ?? post.comments.length, locale)}</span>}
        </button>
        <FeedRepostAction compact thread={thread} mode={layout === 'thread' ? 'repost' : 'combined'} post={post} request={actions.apiFetch} onUpdated={actions.syncFeedPost} onRemoved={actions.removeFeedPost}
          onChanged={actions.onRepostChanged} onShareToChat={actions.onShareToChat} onFeedback={actions.setNotice} />
        {layout === 'thread' ? <FeedRepostAction compact thread mode="share" post={post} request={actions.apiFetch} onUpdated={actions.syncFeedPost} onShareToChat={actions.onShareToChat} onFeedback={actions.setNotice} /> : <PostReactionSummary post={post} onReactionUsers={onReactionUsers} />}
        {thread && <FeedPostActions saveOnly post={post} mine={false} request={actions.apiFetch} onUpdated={actions.syncFeedPost} onDeleted={actions.removeFeedPost} onFeedback={actions.setNotice} />}
      </div>
      {discussion && (
        <section className="feed-inline-comments min-w-0 border-0 py-ui-2" aria-label={trUi("common.ui.commentField")}>
          {discussion}
        </section>
      )}
    </>
  )
}