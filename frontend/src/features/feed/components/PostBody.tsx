import { API } from '../../../shared/lib/config'
import type { Post } from '../types'
import type { PostExtras } from '../utils/postExtras'
import { FeedText } from './FeedDiscussion'
import FeedRepostPreview from './FeedRepostPreview'
import PostMediaAttachments from './PostMediaAttachments'
import PostTravelBlocks from './PostTravelBlocks'
import { postBackgroundClass } from '../utils/postBackgrounds'

type Props = {
  variant: 'card' | 'thread' | 'detail' | 'dialog'
  post: Post
  extras: PostExtras
  token: string
  target: string
  onExpand?: () => void
  onOpenOriginal?: (id: number) => void
}

/** Text, trip and experience blocks, media and shared-post preview of a post. */
export default function PostBody({ variant, post, extras, token, target, onExpand, onOpenOriginal }: Props) {
  const feed = variant === 'card' || variant === 'thread'
  const background = post.background ? `feed-text-background my-2.5 rounded-[--spacing(4.25)] px-3.75 py-6 text-center [&_p]:text-inherit [&_button]:text-inherit [&_small]:text-inherit ${postBackgroundClass(post.background)}` : ''
  const subtitleText = '[&_.feed-text>p]:text-ui-subtitle [&_.feed-text>p]:leading-(--soco-leading-relaxed)'
  const textClass = {
    card: background ? `feed-post-clickable ${background}` : 'feed-post-clickable feed-post-text pt-1.5 [&_.feed-text>p]:mx-0 [&_.feed-text>p]:mt-0 [&_.feed-text>p]:mb-ui-1 [&_.feed-text>p]:text-ui-body [&_.feed-text>p]:leading-(--soco-leading-normal) [&_.feed-translation-error]:text-muted-foreground',
    thread: background ? `feed-post-clickable ${background}` : `feed-thread-caption min-w-0 text-base leading-relaxed [&_.feed-text>p]:m-0 ${subtitleText}`,
    detail: background ? `post-comments-content ${background}` : `post-detail-caption min-w-0 text-base leading-relaxed pb-3 ${subtitleText}`,
    dialog: background ? `post-comments-content ${background}` : 'post-comments-content min-w-0 whitespace-pre-wrap break-words text-base leading-relaxed px-4 pb-3',
  }[variant]
  const slot = feed ? undefined : 'ancestor-content'
  const travel = <PostTravelBlocks extras={extras} author={post.author} />
  const single = post.attachments?.length === 1 && (post.attachments[0].kind === 'image' || post.attachments[0].kind === 'video')

  return <>
    {extras.caption && (
      <div data-slot={slot} className={textClass}>
        <FeedText inlineTranslation={variant === 'thread' || variant === 'detail'} api={API} token={token} target={target}
          text={extras.caption} maxLines={feed ? 5 : undefined} onExpand={onExpand} />
      </div>
    )}
    {feed ? travel : <div data-slot={slot} className={`grid min-w-0 gap-1.5 pb-3 empty:hidden ${variant === 'detail' ? '' : 'px-4'}`}>{travel}</div>}
    {Boolean(post.attachments?.length) && (variant === 'card' ? (
      <div className="feed-media-preview"><PostMediaAttachments post={post} maxVisible={4} /></div>
    ) : variant === 'thread' ? (
      <PostMediaAttachments post={post} layout="carousel" deferVideo />
    ) : variant === 'detail' ? (
      <div data-slot={slot} className={single ? 'min-w-0 [&_[data-slot=post-media-carousel]]:justify-center' : 'min-w-0'}>
        <PostMediaAttachments post={post} layout="carousel" deferVideo />
      </div>
    ) : (
      <div className="post-comments-media min-w-0 [&_img]:max-h-[65dvh] [&_video]:max-h-[65dvh] [&_img]:object-contain [&_video]:object-contain"><PostMediaAttachments post={post} /></div>
    ))}
    {onOpenOriginal && <FeedRepostPreview post={post} onOpen={onOpenOriginal} />}
  </>
}
