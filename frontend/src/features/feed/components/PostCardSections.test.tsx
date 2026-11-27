// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import type { Post } from '../types'
import { PostCardToolbar } from './PostCardSections'

it('keeps the composer mounted and opens the full post detail from the comment action', () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const container = document.createElement('div')
  document.body.append(container)
  const root = createRoot(container)
  const post = { id: 1, author: 'alice', visibility: 'private', liked: false } as Post
  const noop = vi.fn()
  const openPost = vi.fn()

  try {
    act(() => root.render(
      <PostCardToolbar
        post={post}
        busy={false}
        like={vi.fn(async () => {})}
        apiFetch={vi.fn() as unknown as (path: string, init?: RequestInit) => Promise<Response>}
        syncFeedPost={noop}
        removeFeedPost={noop}
        setNotice={noop}
        discussion={<textarea aria-label="Viết bình luận" />}
        openPost={openPost}
      />,
    ))

    const composer = container.querySelector('textarea')
    const commentButton = container.querySelector<HTMLButtonElement>('button[aria-label="Mở bài viết để bình luận"]')
    expect(composer).not.toBeNull()
    expect(container.querySelector('.feed-inline-comments')).not.toBeNull()
    expect(commentButton).not.toBeNull()
    expect(commentButton?.getAttribute('aria-controls')).toBeNull()

    act(() => commentButton?.click())
    expect(openPost).toHaveBeenCalledTimes(1)
    expect(document.activeElement).not.toBe(composer)
  } finally {
    act(() => root.unmount())
    container.remove()
    vi.unstubAllGlobals()
  }
})

it('shows compact real counts and the most common reactions without duplicating the stats row', () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const container = document.createElement('div')
  const root = createRoot(container)
  const post = {
    id: 2, author: 'alice', liked: false, likes: 7300, repostCount: 709,
    comments: Array.from({ length: 186 }, (_, id) => ({ id })),
    reactions: [{ emoji: '❤️', count: 300 }, { emoji: '👍', count: 7000 }, { emoji: '😮', count: 0 }],
  } as Post
  const onReactionUsers = vi.fn()
  const like = vi.fn(async () => {})
  try {
    act(() => root.render(<PostCardToolbar
      post={post} busy={false} like={like} apiFetch={vi.fn()} syncFeedPost={vi.fn()}
      removeFeedPost={vi.fn()} setNotice={vi.fn()} openPost={vi.fn()} onReactionUsers={onReactionUsers}
    />))
    const row = container.querySelector('[data-slot="post-compact-actions"]')
    const buttons = Array.from(row!.querySelectorAll<HTMLButtonElement>('button:not([inert] button)'))
    expect(buttons.slice(0, 3).map(button => button.textContent)).toEqual(['7,3K', '186', '709'])
    expect(buttons[3].querySelectorAll('span')).toHaveLength(2)
    expect(buttons[3].querySelector('.lucide-thumbs-up')).not.toBeNull()
    expect(buttons[3].querySelector('.lucide-heart')).not.toBeNull()
    act(() => buttons[3].click())
    expect(onReactionUsers).toHaveBeenCalledWith(post)
    act(() => buttons[0].click())
    expect(like).toHaveBeenCalledWith(post, '❤️')
  } finally {
    act(() => root.unmount())
    vi.unstubAllGlobals()
  }
})
