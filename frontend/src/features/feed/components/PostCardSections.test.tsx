// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import type { Post } from '../types'
import { UiLocaleContext } from '@/shared/i18n/locale'
import { PostCardHeader, PostCardToolbar } from './PostCardSections'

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
    reactions: [{ emoji: '❤️', count: 200 }, { emoji: '👍', count: 7000 }, { emoji: '😆', count: 90 }, { emoji: '😮', count: 10 }, { emoji: '😢', count: 0 }],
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
    expect(buttons[3].querySelectorAll('span[aria-hidden="true"]')).toHaveLength(3)
    expect(buttons[3].firstElementChild?.querySelector('.lucide-thumbs-up')).not.toBeNull()
    expect(buttons[3].lastElementChild?.textContent).toBe('😆')
    expect(buttons[3].classList.contains('-space-x-1')).toBe(true)
    expect(buttons[3].querySelector('.lucide-thumbs-up')).not.toBeNull()
    expect(buttons[3].querySelector('.lucide-heart')).not.toBeNull()
    act(() => buttons[3].click())
    expect(onReactionUsers).toHaveBeenCalledWith(post)
    act(() => buttons[0].click())
    expect(like).toHaveBeenCalledWith(post, '👍')
  } finally {
    act(() => root.unmount())
    vi.unstubAllGlobals()
  }
})

it('localizes post age, quote status and engagement for every app locale without changing the author', () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.spyOn(Date, 'now').mockReturnValue(Date.parse('2026-11-27T09:00:00Z'))
  const container = document.createElement('div')
  const root = createRoot(container)
  const noop = vi.fn()
  const post = { id: 1, author: 'alice', createdAt: '2026-11-27T04:00:00Z', visibility: 'public', repostKind: 'quote', content: 'Nội dung gốc', liked: false, likes: 0, comments: [], repostCount: 1 } as Post
  try {
    for (const [locale, age, quoted] of [
      ['vi','5 giờ trước','Đã trích dẫn','0 lượt thích','1 lượt đăng lại'],
      ['en','5 hours ago','Quoted','0 likes','1 repost'],
      ['zh','5小时前','已引用','0 次点赞','1 次转发'],
      ['ja','5 時間前','引用済み','いいね 0 件','再投稿 1 件'],
      ['ko','5시간 전','인용함','좋아요 0개','재게시 1회'],
    ]) {
      act(() => root.render(<UiLocaleContext.Provider value={{locale}}>
        <PostCardHeader post={post} authorLabel="Nguyễn An" name="alice" openPost={noop}
          apiFetch={vi.fn()} syncFeedPost={noop} removeFeedPost={noop} setNotice={noop} />
        <PostCardToolbar post={post} busy={false} like={vi.fn()} apiFetch={vi.fn()} syncFeedPost={noop} removeFeedPost={noop} setNotice={noop} openPost={noop} onReactionUsers={noop} />
      </UiLocaleContext.Provider>))
      expect(container.querySelector('.feed-post-open-date')?.textContent).toBe(age)
      expect(container.querySelector('.feed-post-author')?.textContent).toContain(quoted)
      expect(container.querySelector('.feed-post-author strong')?.textContent).toBe('Nguyễn An')
      expect(container.querySelector('.feed-post-like')?.textContent).toBe('')
      expect(container.querySelector('.feed-post-like')?.getAttribute('aria-label')).toBeTruthy()
      expect(container.querySelector('.feed-repost-action')?.textContent).toBe('1')
      expect(container.querySelector('.post-detail-trigger')?.textContent).toBe('')
    }
  } finally { act(() => root.unmount()); vi.restoreAllMocks(); vi.unstubAllGlobals() }
})

it('renders a separate check-in pill and keeps mood and tagged profiles in the author line in all five locales', () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const container = document.createElement('div')
  const root = createRoot(container)
  const onAuthorOpen = vi.fn()
  const post = { id: 3, author: 'alice', visibility: 'friends', createdAt: '2026-11-27T04:00:00Z', content: `📍 Hà Nội Phố [map:21.030000,105.850000]\n👥 Cùng với @bob, @an, @lan\n😊 Đang cảm thấy vui vẻ\nCaption`, likes: 0, liked: false, comments: [] } as Post
  try {
    for (const [locale, feeling] of [['vi', 'vui vẻ'], ['en', 'happy'], ['zh', '开心'], ['ja', '楽しい'], ['ko', '행복해요']]) {
      act(() => root.render(<UiLocaleContext.Provider value={{locale}}>
        <PostCardHeader post={post} authorLabel="Nguyễn An" name="alice" onAuthorOpen={onAuthorOpen} taggedNames={{ bob: 'Bob Trần' }} openPost={vi.fn()}
          apiFetch={vi.fn()} syncFeedPost={vi.fn()} removeFeedPost={vi.fn()} setNotice={vi.fn()} />
      </UiLocaleContext.Provider>))
      const line = container.querySelector('[data-slot="post-author-line"]')!
      expect(line.textContent).toContain('Nguyễn An')
      expect(line.textContent).not.toContain('Hà Nội Phố')
      expect(line.querySelector('.feed-post-open-date')).not.toBeNull()
      const location = container.querySelector<HTMLAnchorElement>('[data-source="checkin"]')!
      expect(location.textContent).toContain('Hà Nội Phố')
      expect(location.parentElement?.classList.contains('col-span-2')).toBe(true)
      expect(line.textContent).toContain('Bob Trần')
      expect(line.textContent).toContain(feeling)
      expect(location.href).toContain('21.03%2C105.85')
      expect(container.querySelectorAll('a[href*="maps/search"]')).toHaveLength(1)
      expect(line.textContent).not.toContain('Caption')
    }
    const tagged = [...container.querySelectorAll('button')].find(button => button.textContent === 'Bob Trần')!
    act(() => tagged.click())
    expect(onAuthorOpen).toHaveBeenCalledWith('bob')
    const more = container.querySelector<HTMLButtonElement>('[data-slot="post-author-line"] button[aria-expanded="false"]:last-child')!
    act(() => more.click())
    expect(container.querySelector('[data-slot="post-author-line"]')?.textContent).toContain('@lan')
  } finally { act(() => root.unmount()); vi.unstubAllGlobals() }
})

it('uses a single heart toggle, separate repost and share actions, and no reaction picker in thread layout', () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const host = document.createElement('div')
  const root = createRoot(host)
  const like = vi.fn(async () => {})
  const noop = vi.fn()
  const post = { id: 8, author: 'alice', content: 'Hello', createdAt: '2026-11-30T08:00:00Z', visibility: 'public', liked: false, likes: 4, repostCount: 2, comments: [] } as Post
  const render = (value: Post) => act(() => root.render(<PostCardToolbar layout="thread" post={value} busy={false}
    like={like} apiFetch={vi.fn()} syncFeedPost={noop} removeFeedPost={noop} setNotice={noop} openPost={noop} onReactionUsers={noop} />))
  try {
    render(post)
    const buttons = host.querySelectorAll('button')
    expect(buttons).toHaveLength(5)
    expect(buttons[0].querySelector('.lucide-heart')).not.toBeNull()
    expect(buttons[0].getAttribute('aria-pressed')).toBe('false')
    expect(buttons[2].querySelector('.lucide-repeat-2')).not.toBeNull()
    expect(buttons[3].querySelector('.lucide-send')).not.toBeNull()
    expect(buttons[4].querySelector('.lucide-bookmark')).not.toBeNull()
    act(() => buttons[0].click())
    expect(like).toHaveBeenLastCalledWith(post, '❤️')
    const legacy = { ...post, liked: true, myReaction: '👍' }
    render(legacy)
    expect(buttons[0].getAttribute('aria-pressed')).toBe('true')
    expect(buttons[0].classList.contains('post-thread-like')).toBe(true)
    expect(buttons[0].querySelector('.lucide-heart')?.getAttribute('fill')).toBe('currentColor')
    act(() => buttons[0].click())
    expect(like).toHaveBeenLastCalledWith(legacy, '👍')
  } finally { act(() => root.unmount()); vi.unstubAllGlobals() }
})
