import { useUiTranslation, useUiLocale, formatUiRelativeTime } from '@/shared/i18n/locale'
import PostLocationTag from './PostLocationTag'
import PostExtrasView from './PostExtrasView'
import { parsePostExtras } from '../utils/postExtras'
import type { ReactNode } from 'react'

import UserAvatar from '../../../shared/ui/UserAvatar'
import { Heart, MessageCircle, ThumbsUp } from 'lucide-react'
import type { Post } from '../types'
import type { ToastKind } from '../../../shared/utils/toast'
import FeedPostActions from './FeedPostActions'
import FeedLikeButton from './FeedLikeButton'
import FeedRepostAction from './FeedRepostAction'
import { compactPostActionClassName, formatPostActionCount } from './postCompactActions'

type PostActions = {
  apiFetch: (path: string, init?: RequestInit) => Promise<Response>
  syncFeedPost: (post: Post) => void
  removeFeedPost: (id: number) => void
  setNotice: (text: string, kind?: ToastKind) => void
  onShareToChat?: (url: string) => void
  onRepostChanged?: () => void
}

export function PostCardHeader({
  post, authorLabel, name, onAuthorOpen, onEditPost, openPost, taggedNames, ...actions
}: PostActions & {
  post: Post
  authorLabel: string
  taggedNames?: Record<string, string>
  name: string
  onAuthorOpen?: (username: string) => void
  onEditPost?: (post: Post) => void
  openPost: () => void
}) {
  const trUi = useUiTranslation()
  const locale = useUiLocale()

  return (
    <header className="feed-post-header post-card-header flex w-full min-w-0 items-start gap-[9px]">
      <UserAvatar username={post.author} name={authorLabel} className="avatar size-10! basis-10! shrink-0! rounded-full! bg-none! bg-secondary! text-primary!" />
      <div className="feed-post-author flex min-h-10 min-w-0 flex-1 items-start justify-between gap-2">
        <div className="grid min-w-0 flex-1 grid-cols-[minmax(0,1fr)] gap-[3px]">
          <div className="min-w-0 text-base leading-snug [overflow-wrap:anywhere]" data-slot="post-author-line">
            <strong className="inline! font-bold! text-foreground!">
              {onAuthorOpen ? <button type="button" className="visitor-name-link inline! whitespace-normal!" onClick={() => onAuthorOpen(post.author)}>{authorLabel}</button> : authorLabel}
            </strong>
            <PostExtrasView inline extras={parsePostExtras(post.content ?? '')} onAuthorOpen={onAuthorOpen} taggedNames={taggedNames} />
          </div>
          {post.repostKind && <span className="block text-sm text-muted-foreground">{trUi(post.repostKind === 'quick' ? 'feed.reposted' : 'feed.quoted')}</span>}
          <small className="block! text-xs! text-[#7889aa]!">
            <button type="button" className="feed-post-open-date inline! min-h-0! border-0! bg-none! bg-transparent! p-0! text-inherit hover:underline" aria-label={trUi("common.ui.openPost")} onClick={openPost}>{formatUiRelativeTime(post.createdAt, locale, trUi('feed.justNow'))}</button>
            {' · '}{post.visibility === 'private' ? trUi("profile.onlyMe") : post.visibility === 'friends' ? trUi("contacts.friends") : trUi("common.public")}
          </small>
          {post.visibility === 'public' && post.publishLocation && <PostLocationTag post={post} />}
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
  const trUi = useUiTranslation()
  if (!post.likes || !onReactionUsers) return null
  const reactions = [...(post.reactions ?? [])].filter(reaction => reaction.count > 0)
    .sort((a, b) => b.count - a.count).slice(0, 3)
  const icons = reactions.length ? reactions.map(reaction => reaction.emoji) : ['👍']
  return (
    <button type="button" className="ml-auto! w-auto! flex-none! inline-flex! min-h-control-touch! shrink-0 items-center justify-end -space-x-1 border-0! bg-transparent! px-0! py-0! cursor-pointer focus-visible:outline-2 focus-visible:outline-ring"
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
  post, busy, like, discussion, openPost, onReactionUsers, ...actions
}: PostActions & {
  post: Post
  busy: boolean
  like: (post: Post, emoji?: string) => Promise<void>
  discussion?: ReactNode
  onReactionUsers?: (post: Post) => void
  openPost: () => void
}) {
  const trUi = useUiTranslation()
  const locale = useUiLocale()
  return (
    <>
      <div data-slot="post-compact-actions" className="flex w-full min-w-0 flex-nowrap items-center gap-x-0 gap-y-0 pl-0! pr-3! app-desktop:pr-4!">
        <FeedLikeButton post={post} busy={busy} count={post.likes ?? 0} onLike={(emoji) => void like(post, emoji)} />
        <button type="button" className={`post-detail-trigger ${compactPostActionClassName}`}
          aria-label={trUi("common.ui.openPostComment")} onClick={openPost}>
          <MessageCircle size={18} aria-hidden="true" />{Boolean(post.comments?.length) && <span>{formatPostActionCount(post.comments.length, locale)}</span>}
        </button>
        <FeedRepostAction compact post={post} request={actions.apiFetch} onUpdated={actions.syncFeedPost} onRemoved={actions.removeFeedPost}
          onChanged={actions.onRepostChanged} onShareToChat={actions.onShareToChat} onFeedback={actions.setNotice} />
        <PostReactionSummary post={post} onReactionUsers={onReactionUsers} />
      </div>
      {discussion && (
        <section className="feed-inline-comments min-w-0 border-0! pt-2! pb-2" aria-label={trUi("common.ui.commentField")}>
          {discussion}
        </section>
      )}
    </>
  )
}