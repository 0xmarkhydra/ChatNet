import UserAvatar from '../../../shared/ui/UserAvatar'
import { useEffect, useState, type MouseEvent, type ReactNode } from 'react'
import { Repeat2 } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { requestPostDetail } from '../api/posts'
import FeedRepostAction from './FeedRepostAction'
import FeedRepostPreview from './FeedRepostPreview'
import { userLabel } from '../../../shared/utils/userLabel'
import type { Post } from '../types'
import type { ToastKind } from '../../../shared/utils/toast'
import { API } from '../../../shared/lib/config'
import { FeedText } from './FeedDiscussion'
import { parsePostExtras } from '../utils/postExtras'
import PostMediaAttachments from './PostMediaAttachments'
import PostExperienceBlock from './PostExperienceBlock'
import PostTripBlock from './PostTripBlock'
import { PostCardHeader, PostCardToolbar } from './PostCardSections'

export type PostCardLayout = 'classic' | 'thread'

type Props = {
  layout?: PostCardLayout;
  post: Post;
  name: string;
  ownDisplayName?: string;
  onAuthorOpen?: (username: string) => void;
  apiFetch: (path: string, init?: RequestInit) => Promise<Response>;
  syncFeedPost: (post: Post) => void;
  removeFeedPost: (id: number) => void;
  setNotice: (text: string, kind?: ToastKind) => void;
  token: string;
  translationPreferencesLoaded: boolean;
  targetLanguage: string;
  setActivePostId: (id: number) => void;
  discussion?: ReactNode;
  likePreviews: Record<number, boolean>;
  like: (post: Post, emoji?: string) => Promise<void>;
  onReactionUsers: (post: Post) => void;
  showSave?: boolean;
  onEditPost?: (post: Post) => void;
  onShareToChat?: (url: string) => void;
  onRepostChanged?: () => void;
  taggedNames?: Record<string, string>;
};

export default function FeedPostCard(props: Props) {
  if (props.post.repostKind === 'quick' && props.post.originalPost) {
    return <QuickRepostCard key={`${props.name}:${props.post.id}:${props.post.originalPost.id}`} {...props} />
  }
  return <OriginalPostCard {...props} />
}

function QuickRepostCard(props: Props) {
  const { post, apiFetch, name, onAuthorOpen } = props
  const trUi = useUiTranslation()
  const source = post.originalPost!
  const [original, setOriginal] = useState<Post | null>(null)
  const [failed, setFailed] = useState(false)
  useEffect(() => {
    let active = true
    void requestPostDetail(apiFetch, source.id).then(async response => {
      if (!response.ok) throw new Error('source unavailable')
      const data = await response.json() as Post
      if (data.id !== source.id || data.repostKind) throw new Error('invalid source')
      if (active) setOriginal(data)
    }).catch(() => { if (active) setFailed(true) })
    return () => { active = false }
  }, [apiFetch, source.id, name])

  const label = userLabel(post.authorDisplayName, post.author)
  const attribution = <div className="flex items-center gap-2 px-5 pt-3 text-sm font-medium text-muted-foreground app-mobile:px-3" data-slot="repost-attribution">
    <Repeat2 size={16} aria-hidden="true" />
    {onAuthorOpen ? <button type="button" className="hover:underline" onClick={() => onAuthorOpen(post.author)}>{trUi('feed.authorReposted', { name: label })}</button> : <span>{trUi('feed.authorReposted', { name: label })}</span>}
  </div>
  return <div data-post-id={post.id} className="min-w-0 bg-card">
    {attribution}
    {original ? <OriginalPostCard {...props} post={original} discussion={undefined} syncFeedPost={updated => { if (updated.id === source.id) setOriginal(updated); props.syncFeedPost(updated) }} like={async (item, emoji) => {
      await props.like(item, emoji)
      const response = await requestPostDetail(apiFetch, source.id).catch(() => null)
      if (response?.ok) setOriginal(await response.json() as Post)
    }} /> : <button type="button" className="feed-repost-source flex w-full min-w-0 items-start gap-3 px-5 py-4 text-left text-foreground" onClick={() => props.setActivePostId(source.id)}>
      <UserAvatar username={source.author} name={userLabel(source.authorDisplayName, source.author)} className="feed-post-thread-avatar" />
      <span className="grid min-w-0 flex-1 gap-1"><strong>{userLabel(source.authorDisplayName, source.author)}</strong>{!failed && <span className="whitespace-pre-wrap break-words">{parsePostExtras(source.content).caption}</span>}<span className="text-sm text-muted-foreground">{trUi('feed.originalPost')}</span></span>
    </button>}
  </div>
}

function OriginalPostCard({
  post,
  name,
  ownDisplayName,
  onAuthorOpen,
  apiFetch,
  syncFeedPost,
  removeFeedPost,
  setNotice,
  token,
  translationPreferencesLoaded,
  targetLanguage,
  setActivePostId,
  discussion,
  likePreviews,
  like,
  onReactionUsers,
  onEditPost,
  onRepostChanged,
  onShareToChat,
  taggedNames,
  layout = 'classic',
}: Props) {
  const authorLabel = userLabel(post.author === name ? (ownDisplayName || post.authorDisplayName) : post.authorDisplayName, post.author)
  const likeBusy = likePreviews[post.id] !== undefined
  const extras = parsePostExtras(post.content)
  const openPost = () => setActivePostId(post.id)

  const thread = layout === 'thread'
  function openCard(event: MouseEvent<HTMLElement>) {
    const target = event.target
    if (event.defaultPrevented || event.button !== 0 || !(target instanceof Element) || !event.currentTarget.contains(target)) return
    if (target.closest('button,a,input,textarea,select,label,video,audio,[contenteditable=true],[role=button],[role=link],[role=menu],[role=dialog],.feed-inline-comments,.feed-repost-preview,[data-slot=post-compact-actions]')) return
    if (window.getSelection()?.toString()) return
    openPost()
  }
  return (
    <article data-post-id={post.id} data-layout={layout} onClick={openCard} className={thread ? 'grid cursor-pointer w-full min-w-0 grid-cols-[auto_minmax(0,1fr)] items-start gap-x-3 border-0 border-b border-border-subtle bg-card px-5 py-4 app-mobile:px-3' : "feed-post-card cursor-pointer flex flex-col gap-y-2 min-w-0 m-0 px-0 pt-[14px] pb-0 overflow-hidden rounded-none border-x-0 border-y border-border-subtle bg-white shadow-none app-desktop:rounded-2xl app-desktop:border-0 app-desktop:shadow-[0_3px_16px_rgba(30,51,96,0.06)] [&>.feed-post-header]:px-4"}>
        {thread && <button type="button" className="row-span-2 self-start rounded-full border-0 bg-transparent p-0" onClick={() => onAuthorOpen?.(post.author)} aria-label={authorLabel}><UserAvatar username={post.author} name={authorLabel} className="feed-post-thread-avatar" /></button>}
        <PostCardHeader layout={layout} post={post} authorLabel={authorLabel} name={name} onAuthorOpen={onAuthorOpen} taggedNames={taggedNames}
          onEditPost={onEditPost} openPost={openPost} apiFetch={apiFetch} syncFeedPost={syncFeedPost}
          removeFeedPost={removeFeedPost} setNotice={setNotice} onRepostChanged={onRepostChanged} />
        <div className={thread ? "col-start-2 grid w-full min-w-0 gap-2 [&>*]:min-w-0" : "feed-post-body grid w-full min-w-0 gap-0 [&>*]:min-w-0 [&>*:not([data-slot=post-compact-actions])+*:not([data-slot=post-compact-actions])]:mt-1.5 [&>*:not(.feed-media-preview):not(.feed-post-toolbar):not([data-slot=post-compact-actions])]:px-4"}>
        {extras.caption && (
          <div className={post.background ? 'feed-post-clickable feed-text-background bg-' + post.background : thread ? 'feed-thread-caption min-w-0 text-base leading-relaxed' : 'feed-post-clickable feed-post-text pt-1.5'}>
            <FeedText inlineTranslation={thread} api={API} token={token}
              target={translationPreferencesLoaded ? targetLanguage : ''}
              text={extras.caption} maxLines={5} onExpand={() => setActivePostId(post.id)} />
          </div>
        )}
        <PostTripBlock trip={extras.trip} author={post.author} className={extras.caption ? '' : 'mt-2'} />
        <PostExperienceBlock extras={extras} className={extras.caption || extras.trip ? '' : 'mt-2'} />
        {Boolean(post.attachments?.length) && (thread ? <PostMediaAttachments post={post} layout="carousel" deferVideo /> : (
          <div className="feed-media-preview">
            <PostMediaAttachments post={post} />
          </div>
        ))}
        <FeedRepostPreview post={post} onOpen={setActivePostId} />
        {post.repostKind === 'quick' && <div className="feed-post-toolbar">
          <FeedRepostAction post={post} request={apiFetch} onUpdated={syncFeedPost}
            onShareToChat={onShareToChat} onFeedback={setNotice} />
        </div>}
        {post.repostKind !== 'quick' && <>
        <PostCardToolbar layout={layout} post={post} busy={likeBusy} like={like} apiFetch={apiFetch}
          syncFeedPost={syncFeedPost} removeFeedPost={removeFeedPost} setNotice={setNotice}
          onRepostChanged={onRepostChanged} onShareToChat={onShareToChat}
          discussion={!thread && post.author === name ? discussion : undefined} openPost={openPost} onReactionUsers={onReactionUsers} />
        </>}
      </div>
      </article>
  )
}