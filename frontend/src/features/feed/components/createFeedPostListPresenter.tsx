import type { ComponentProps, ReactNode } from 'react'
import FeedPostCard from './FeedPostCard'
import type { Post } from '../types'

type SharedCardProps = Omit<ComponentProps<typeof FeedPostCard>,
  'post' | 'setActivePostId' | 'discussion' | 'layout' | 'showSave' | 'onReactionUsers'
>

type Options = {
  card: SharedCardProps
  onOpenPost: (id: number) => void
  renderDiscussion: (post: Post) => ReactNode
  onReactionUsers: (post: Post) => void
}

/** Builds the same FeedPostCard elements and keys for feed/profile timelines. */
export function createFeedPostListPresenter({
  card, onOpenPost, renderDiscussion, onReactionUsers,
}: Options) {
  return (items: Post[], showSave = false, onOpen = onOpenPost, layout: 'classic' | 'thread' = 'classic') =>
    items.map(post => (
      <FeedPostCard
        {...card}
        key={post.id}
        post={post}
        layout={layout}
        setActivePostId={onOpen}
        discussion={layout === 'classic' && post.author === card.name ? renderDiscussion(post) : undefined}
        showSave={showSave}
        onReactionUsers={onReactionUsers}
      />
    ))
}